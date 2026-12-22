/* How fast a few of OpenSSL's operations are in C: src/Main.kpp's operations, by the same calls. */
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/rsa.h>
#include <openssl/ssl.h>
#include <openssl/x509.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#define BLOCK_SIZE 16384

static unsigned char block[BLOCK_SIZE], sealed[BLOCK_SIZE + 64];
static EVP_CIPHER_CTX *aes, *chacha;
static EVP_PKEY *ours, *theirs, *p256, *rsa;
static unsigned char p256Signature[512];
static size_t p256Length;
static SSL_CTX *serverContext, *clientContext;

static double now(void)
{
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return time.tv_sec + time.tv_nsec / 1e9;
}

static void need(int good, const char *what)
{
    if (good)
        return;
    printf("%s failed: %s\n", what, ERR_error_string(ERR_peek_last_error(), NULL));
    exit(1);
}

/* The best of five rounds of 0.3 s or more, in MB/s of the block (blocks) or in operations per second. */
static void measure(const char *name, int blocks, void (*operation)(void))
{
    double best = 0;
    for (int round = 0; round < 5; ++round) {
        double start = now(), took = 0;
        long count = 0;
        while (took < 0.3) {
            for (int i = 0; i < 8; ++i)
                operation();
            count += 8;
            took = now() - start;
        }
        if (count / took > best)
            best = count / took;
    }
    printf("%s: %.1f %s\n", name, blocks ? best * BLOCK_SIZE / 1e6 : best, blocks ? "MB/s" : "/s");
}

static void digest(void)
{
    unsigned char result[32];
    need(EVP_Digest(block, BLOCK_SIZE, result, NULL, EVP_sha256(), NULL) == 1, "a digest");
}

static void seal(EVP_CIPHER_CTX *context)
{
    static const unsigned char iv[12];
    int length = 0;
    need(EVP_EncryptInit_ex(context, NULL, NULL, NULL, iv) == 1
         && EVP_EncryptUpdate(context, sealed, &length, block, BLOCK_SIZE) == 1
         && EVP_EncryptFinal_ex(context, sealed + length, &length) == 1, "encryption");
}
static void sealAes(void) { seal(aes); }
static void sealChacha(void) { seal(chacha); }

static void derive(void)
{
    EVP_PKEY_CTX *context = EVP_PKEY_CTX_new(ours, NULL);
    unsigned char secret[32];
    size_t length = sizeof(secret);
    need(EVP_PKEY_derive_init(context) == 1 && EVP_PKEY_derive_set_peer(context, theirs) == 1
         && EVP_PKEY_derive(context, secret, &length) == 1, "a shared secret");
    EVP_PKEY_CTX_free(context);
}

static size_t sign(EVP_PKEY *key, unsigned char *signature, size_t length)
{
    EVP_MD_CTX *context = EVP_MD_CTX_new();
    need(EVP_DigestSignInit(context, NULL, EVP_sha256(), NULL, key) == 1
         && EVP_DigestSign(context, signature, &length, block, 32) == 1, "a signature");
    EVP_MD_CTX_free(context);
    return length;
}
static void signP256(void) { unsigned char signature[512]; sign(p256, signature, sizeof(signature)); }
static void signRsa(void) { unsigned char signature[512]; sign(rsa, signature, sizeof(signature)); }

static void verifyP256(void)
{
    EVP_MD_CTX *context = EVP_MD_CTX_new();
    need(EVP_DigestVerifyInit(context, NULL, EVP_sha256(), NULL, p256) == 1
         && EVP_DigestVerify(context, p256Signature, p256Length, block, 32) == 1, "a signature's check");
    EVP_MD_CTX_free(context);
}

static X509 *selfSigned(EVP_PKEY *key)
{
    X509 *certificate = X509_new();
    X509_gmtime_adj(X509_getm_notBefore(certificate), 0);
    X509_gmtime_adj(X509_getm_notAfter(certificate), 86400);
    X509_set_pubkey(certificate, key);
    need(X509_sign(certificate, key, EVP_sha256()) > 0, "a certificate");
    return certificate;
}

/* A client and a server in this thread, each with a memory end of one connection. */
static void handshake(void)
{
    SSL *server = SSL_new(serverContext), *client = SSL_new(clientContext);
    BIO *serverEnd, *clientEnd;
    need(BIO_new_bio_pair(&serverEnd, 0, &clientEnd, 0) == 1, "a connection");
    SSL_set_bio(server, serverEnd, serverEnd);
    SSL_set_bio(client, clientEnd, clientEnd);
    SSL_set_accept_state(server);
    SSL_set_connect_state(client);
    for (int i = 0; i < 4; ++i) {
        SSL_do_handshake(client);
        SSL_do_handshake(server);
    }
    need(SSL_is_init_finished(server) == 1 && SSL_is_init_finished(client) == 1
         && SSL_version(client) == TLS1_3_VERSION, "a handshake");
    SSL_free(server);
    SSL_free(client);
}

int main(void)
{
    static const unsigned char key[32] = {1, 2, 3};
    aes = EVP_CIPHER_CTX_new();
    chacha = EVP_CIPHER_CTX_new();
    need(EVP_EncryptInit_ex(aes, EVP_aes_128_gcm(), NULL, key, NULL) == 1
         && EVP_EncryptInit_ex(chacha, EVP_chacha20_poly1305(), NULL, key, NULL) == 1, "a cipher");
    ours = EVP_PKEY_Q_keygen(NULL, NULL, "X25519");
    theirs = EVP_PKEY_Q_keygen(NULL, NULL, "X25519");
    p256 = EVP_EC_gen("P-256");
    rsa = EVP_RSA_gen(2048);
    need(ours && theirs && p256 && rsa, "a key");
    p256Length = sign(p256, p256Signature, sizeof(p256Signature));
    serverContext = SSL_CTX_new(TLS_server_method());
    clientContext = SSL_CTX_new(TLS_client_method());
    need(SSL_CTX_use_certificate(serverContext, selfSigned(p256)) == 1
         && SSL_CTX_use_PrivateKey(serverContext, p256) == 1, "a server");

    measure("SHA-256", 1, digest);
    measure("AES-128-GCM", 1, sealAes);
    measure("ChaCha20-Poly1305", 1, sealChacha);
    measure("X25519", 0, derive);
    measure("ECDSA P-256, sign", 0, signP256);
    measure("ECDSA P-256, verify", 0, verifyP256);
    measure("RSA-2048, sign", 0, signRsa);
    measure("TLS 1.3 handshake", 0, handshake);
    return 0;
}
