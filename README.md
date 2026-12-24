# OpenSSL for kpp

[OpenSSL](https://www.openssl.org) 3.5.10, the long-term-support release of the TLS and cryptography library by the
OpenSSL Project, converted to [kpp](https://github.com/kovarex/kpp) by kpp's converter: a port. This is an altered
version of OpenSSL, not the original: its C sources were converted to kpp, as described below. OpenSSL's licence is in
[LICENSE](LICENSE), the port's own files' in [LICENSE-kpp](LICENSE-kpp).

**The port is meant for Linux and FreeBSD** (x86-64, and arm64 on Linux), where programs use OpenSSL. It builds for
Windows (x86-64) too, so that a program that uses it builds for each of its targets, but there only its own
known-answer tests run, not OpenSSL's ([Known gaps](#known-gaps)). Its conversion is made for the three (build.kpp's
`targets()`): one `src/`, whose code is each platform's where OpenSSL's `#if` lines choose by platform. On Windows a
program that uses it links bcrypt (build.kpp's `systemLibrary`), whose BCryptGenRandom gives OpenSSL its entropy there,
as C's build links it.

**It is OpenSSL's C code, without its assembly.** For AES, AES-GCM and SHA-256 the port has code of its own in the
assembly's place, by the instructions that processors have for them ([instructions/](#instructions)): SHA-256 is as fast
as with the assembly, AES-GCM a third as fast, and how long AES takes does not depend on its key. The rest is as fast as
the same C built by clang, and slower than with the assembly ([Speed and timing](#speed-and-timing)).

```kpp
// build.kpp
project.use("openssl", "3.5.10");

// SHA-256 of "abc"
u8 digest[openssl::EVP_MAX_MD_SIZE];
u32 length = 0;
openssl::EVP_Digest("abc", 3, digest, &length, openssl::EVP_sha256(), nullptr);

// a TLS connection to kpp.net, its certificate checked with the system's authorities
openssl::SSL_CTX* context = openssl::SSL_CTX_new(openssl::TLS_client_method());
openssl::SSL_CTX_set_min_proto_version(context, openssl::TLS1_2_VERSION);
openssl::SSL_CTX_set_default_verify_paths(context);
openssl::SSL_CTX_set_verify(context, openssl::SSL_VERIFY_PEER, nullptr);
openssl::BIO* connection = openssl::BIO_new_ssl_connect(context);
openssl::SSL* ssl = nullptr;
openssl::BIO_get_ssl(connection, &ssl);
openssl::SSL_set_tlsext_host_name(ssl, "kpp.net");
openssl::SSL_set1_host(ssl, "kpp.net");
openssl::BIO_set_conn_hostname(connection, "kpp.net:443");
if (openssl::BIO_do_connect(connection) != 1)
  std::println(openssl::ERR_error_string(openssl::ERR_peek_last_error(), nullptr));
```

The library is scoped ([kpp's design.md](https://github.com/kovarex/kpp/blob/master/docs/design.md) 16): a program
writes its names `openssl::EVP_sha256`, `openssl::SSL_CTX_new`, `openssl::EVP_MD_CTX`. So it writes the macros of
OpenSSL's headers: a number's or a string's is a constant (`openssl::SSL_VERIFY_PEER`,
`openssl::OPENSSL_VERSION_TEXT`), and one with arguments a function, which takes the value of each once
(`openssl::BIO_get_ssl(connection, &ssl)`, `openssl::sk_X509_num(chain)`); some have no name in kpp
([Known gaps](#known-gaps)). Its C functions keep their C names, which C code built with the program calls through
`include/openssl/` (the library's C include directory, `cInclude("include")`), as C code calls C OpenSSL.

## Speed and timing

| | the port | C, the same build | C with its assembly |
|---|---|---|---|
| SHA-256 | 1343 MB/s | 240 MB/s | 1319 MB/s |
| AES-128-GCM | 4683 MB/s | 127 MB/s | 12500 MB/s |
| ChaCha20-Poly1305 | 363 MB/s | 364 MB/s | 1617 MB/s |
| X25519 | 9061 /s | 25227 /s | 23105 /s |
| ECDSA P-256, sign | 1706 /s | 1615 /s | 29561 /s |
| ECDSA P-256, verify | 2106 /s | 1884 /s | 11497 /s |
| RSA-2048, sign | 377 /s | 363 /s | 2492 /s |
| TLS 1.3 handshake | 499 /s | 482 /s | 1127 /s |

`speed/run.sh` makes this table: one thread, blocks of 16 KB, a handshake's client and server together; here on a cloud
machine's Xeon at 2.1 GHz, with kpp 0.2.3289 (`--release`) and clang 19. The C columns are upstream's C, built as the
port's is ([below](#the-c-build-it-mirrors)) and as Configure builds it by default.

- AES, AES-GCM and SHA-256 use the processor's instructions where it has them: AES's (AES-NI and PCLMULQDQ) are in
  nearly every x86-64 processor, SHA-256's in newer ones (AMD's since Zen, Intel's since Ice Lake). Where it has not,
  they are OpenSSL's C code, as fast as the C beside them. `openssl::OpenSSL_version(openssl::OPENSSL_CPU_INFO)` tells
  what the port found, by the bits of [OPENSSL_ia32cap](https://docs.openssl.org/3.5/man3/OPENSSL_ia32cap/), and the
  environment's variable of that name takes instructions away, as it does in OpenSSL:
  `OPENSSL_ia32cap='~0x200000200000000:~0x20000000'` takes all of these.
- **How long AES takes does not depend on its key and data** with the instructions. Without them it does, as in
  OpenSSL's default build without assembly: the C code reads tables, and another program on the same processor can learn
  of the key from what they leave in the cache. For such a processor a TLS 1.3 program offers ChaCha20-Poly1305 first,
  which has no tables, with `openssl::SSL_CTX_set_ciphersuites`, naming `TLS_CHACHA20_POLY1305_SHA256` before the AES
  ones.
- The rest is as fast as the same C, but for X25519, whose C code uses 128-bit integers, which kpp does not have yet.

## What a release holds, and this repository

A release (`kpp publish`) holds build.kpp, `src/` (the converted kpp), `instructions/` ([below](#instructions)),
`include/openssl/` (OpenSSL's 142 public headers as `make install` installs them on Linux: upstream's 114 and the 28 its
build generates, unchanged but for configuration.h's word of the bignums, `SIXTY_FOUR_BIT`, as `src/` has it on every
platform: [the recipe](#the-recipe-convert)), this README, LICENSE and LICENSE-kpp. The repository also keeps:

- `upstream/`: the files of upstream's release that the conversion and the tests read (the library's 1,589, the
  tests' 906, their sources and the data files their runs name, and its LICENSE.txt and README.md), unchanged, and
  `upstream.json`: the release's URL, its archive's SHA-256
  (`809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`, as `upstream()` in build.kpp gives it) and
  each file's SHA-256.
- `convert/`: the recipe of the conversion (kpp's converter reads it: its `--overrides`), `convert/generated/`, the
  files OpenSSL's build generates before it compiles, which the conversion reads beside upstream's (each platform's
  own in `convert/generated-linux/`, `convert/generated-freebsd/` and `convert/generated-windows/`), and
  `convert/tests/`, the recipe of the tests' conversion.
- `tests/`: the port's tests (`kpp --test` here, below), OpenSSL's own converted into `tests/converted/`.
- `speed/`: the program that measures the port and C's OpenSSL, above.

## How src/ was made

kpp's [tools/ports/convert.py](https://github.com/kovarex/kpp/blob/master/tools/ports/README.md) made it from
`upstream/` and `convert/`, with kpp 0.2.3296 (the version build.kpp's `converter` names), run in kpp's repository
on Linux, for build.kpp's targets, Linux, FreeBSD and Windows (FreeBSD's builds with kpp's FreeBSD sysroot, Windows'
for windows-gnu with llvm-mingw's clang, `MINGW` the root that kpp's `sh tools/sysroot/llvm-mingw.sh` prints):

```
MINGW=LLVM_MINGW python tools/ports/convert.py PORT
```

Its converter (its C rules: `kpp --convert --c-sources`) converted OpenSSL's libcrypto and libssl as OpenSSL's C build
compiles them for each platform (x86-64), the 1,630 files `convert/sources.txt` lists (1,112 C files and their headers;
Linux's build compiles engines/e_afalg.c, FreeBSD's engines/e_devcrypto.c, which the other platforms read empty). It
reads Windows as clang-cl does, MSVC's C (`_MSC_VER`, no `__MINGW32__`), and kpp's C import reads MinGW-w64's headers
there. The three conversions are one text, `src/`'s 1,697 files: Linux's and FreeBSD's first, which differ in
55 places inside OpenSSL's `#if` lines, then Windows' and theirs, which differ in 462. Where they
differ, an `if constexpr (config::platform == ...)` holds each platform's code, and the C headers that some of the
platforms alone import are in their own files (`c-imports-windows.kpp`, `c-imports-linux-freebsd.kpp`,
`c-imports-linux.kpp`, `c-imports-freebsd.kpp`). Then two passes, from builds for the three: each literal `0` that is
a pointer written `nullptr` (1,092 of them, in 162 files), and every name the unused checks report kept
with `[[maybe_unused]]` (2,366). Last, the result builds for Linux, FreeBSD and Windows, debug and release, with the
unused checks on. Then it converts OpenSSL's tests the same way into `tests/converted/` ([Tests](#tests)). `--check`
makes both again and compares: this `src/` and `tests/converted/` are what it gives. The repository's CI does so with
the kpp that `converter` names (`.github/workflows/conversion.yml`).

### The C build it mirrors

```
./Configure linux-x86_64-clang no-asm no-shared no-dso no-module --openssldir=/etc/ssl
./Configure BSD-x86_64 no-asm no-shared no-dso no-module --openssldir=/etc/ssl
./Configure VC-WIN64A no-asm no-shared no-dso no-module no-capieng no-winstore --openssldir=/etc/ssl
```

for Linux, for FreeBSD 14.3 (clang for x86_64-unknown-freebsd14 with kpp's FreeBSD sysroot, on Linux) and for Windows
(configured on Linux for the files its build generates, and checked by clang-cl's preprocessing of its 1,107 compiles
with MinGW-w64's headers: no Windows C library is built), with `-DPEDANTIC -D__STDC_NO_ATOMICS__` added:

- `no-asm`: OpenSSL's C code everywhere, none of its assembly (AES-NI, its SHA and bignum assembly), the same results.
  What `src/` has besides that build's code is the calls of `instructions/`, below.
- `no-shared no-dso no-module`: one static library, the legacy provider built in (`STATIC_LEGACY`), no engines or
  providers loaded from files.
- `PEDANTIC`: no GNU inline assembly and no unaligned-access shortcuts (kpp has no type aligned below its members).
- `__STDC_NO_ATOMICS__`: refcount.h and tsan_assist.h take the GCC `__atomic_*` branch, which kpp compiles; its
  `GET_REF` is a relaxed load where the C11 branch's is an acquire load.
- `--openssldir=/etc/ssl`, where Linux and FreeBSD keep their certificates; `ENGINESDIR` and `MODULESDIR` are
  Configure's defaults for Linux (`/usr/local/lib64/engines-3`, `/usr/local/lib64/ossl-modules`) on every platform
  (FreeBSD's build has `lib`), unused here: no engines or modules are loaded. The three are one text on every
  platform, Windows' too: the converter writes a macro of a string out at its uses, as it is, where the platforms'
  texts could not differ.
- `no-capieng no-winstore` on Windows: the CryptoAPI engine and the Windows certificate store, which need wincrypt.h,
  whose MinGW-w64 version defines X509_NAME, X509_EXTENSIONS, PKCS7_SIGNER_INFO, OCSP_REQUEST and OCSP_RESPONSE as
  macros, which kpp's C import makes the whole program's names beside OpenSSL's types of those names. Linux's and
  FreeBSD's builds have neither.

### instructions/

What OpenSSL's assembly does on x86-64 for AES (crypto/aes/asm/aesni-x86_64.pl), GCM's checksum (ghash-x86_64.pl) and
SHA-256 (sha512-x86_64.pl), and to find what the processor has (x86_64cpuid.pl), written in kpp by the processor's
instructions as functions (`_mm_aesenc_si128`): the port's own code, not a conversion, in the library's scope beside
`src/` (build.kpp's second `root()`). OpenSSL's code calls it where it has a place for such code: for AES through the
names it calls other processors' AES instructions by (aes_platform.h's `HWAES_`), for GCM gcm128.c's `gcm_init_clmul`
and its kin, sha256.c's `sha256_block_data_order`, and cpuid.c's `OPENSSL_ia32_cpuid`. aes_core.c's four functions,
which the key wrap and the low-level interface (`AES_encrypt`) call, use the instructions too. 11 of the recipe's edits
make these calls, under a define of the port's own, `KPP_INSTRUCTIONS`, which no C build has: the
[harness](#the-differential-harness)'s C is OpenSSL's C.

`OtherProcessors.kpp` has the same functions for arm64, which has none of these instructions: OpenSSL's C code runs
there. Its own ones for AES, GCM and SHA-256 are not used.

### The recipe, `convert/`

- `defines.txt`: the builds' defines (above, and `OPENSSL_BUILDING_OPENSSL`, `NDEBUG`, `L_ENDIAN`, `OPENSSL_PIC`) and
  those that call [instructions/](#instructions): `KPP_INSTRUCTIONS`, and sha256.c's own `SHA256_ASM` and
  `INCLUDE_C_SHA256`, with which its C code is `sha256_block_data_order_c`;
  `defines-linux.txt` Linux's own (`OPENSSL_USE_NODELETE`), `defines-freebsd.txt` FreeBSD's (`_THREAD_SAFE`,
  `_REENTRANT`, its configuration's), `defines-windows.txt` Windows' (VC-WIN64A's `OPENSSL_SYS_WIN32`,
  `WIN32_LEAN_AND_MEAN`, `UNICODE`, `_UNICODE`, `_CRT_SECURE_NO_DEPRECATE`, `_WINSOCK_DEPRECATED_NO_WARNINGS`).
- `generated/`: the 50 files the build generates that the conversion reads, as `make` made them from upstream's
  templates (`include/openssl/*.h` from their `.h.in`, `configuration.h`, `opensslv.h`, the DER and parameter tables),
  except `crypto/buildinf.h`, the port's own: util/mkbuildinf.pl's output for the platform `kpp`, the compiler flags
  `kpp` and the release's date (`SOURCE_DATE_EPOCH` of 1 Dec 2026), so that `OpenSSL_version()` names no build machine.
  Each platform's `configuration.h` is in `generated-linux/`, `generated-freebsd/` and `generated-windows/`: they
  differ in the engines each builds, `OPENSSL_NO_DEVCRYPTOENG` on Linux, `OPENSSL_NO_AFALGENG` on FreeBSD, both and
  `OPENSSL_NO_CAPIENG` on Windows, which has `OPENSSL_SYS_WIN64A` too; so do their `crypto/dso_conf.h`, whose
  `DSO_EXTENSION` is `.so` or `.dll`. The bignums' word is `SIXTY_FOUR_BIT`, `unsigned long long`, on every platform
  (`crypto/bn_conf.h` and configuration.h's lines), Windows' word, where Linux's and FreeBSD's builds have
  `SIXTY_FOUR_BIT_LONG`, `unsigned long`, 64 bits there too: the converter writes `BN_ULONG` out at its uses, where
  the platforms' texts could not differ.
- `undefined.txt`: the names the `#if` lines test that no build of OpenSSL here defines (other compilers, systems and
  assembly, debug switches), and those one platform's build alone defines, in a section each; each was checked against
  the C builds' preprocessing of their compiles, Linux's and FreeBSD's 1,108 and Windows' 1,107. The conversion fails
  on any other undefined name.
- `interface.txt`: the public headers, whose names are the library's interface, each by its path, as many have the name
  of another of OpenSSL's headers (`include/openssl/evp.h`, `include/crypto/evp.h`).
- `written-out-macros.txt`: OpenSSL's macros written out at each use before the converter reads the code, as C expands
  them there: types and declarations a parse cannot read through a macro (`STACK_OF(X509) *chain;`, the ASN.1
  templates' `ASN1_SEQUENCE(X509_ALGOR) = { ... } ASN1_SEQUENCE_END(X509_ALGOR)`, the provider dispatch tables).
- `in-place-includes.txt`: the files that include another as their own code (the `.inc` files of the providers, des's
  ncbc_enc.c, o_dir.c's LPdir_unix.c).
- `includer-headers.txt`: headers whose `#if` lines test a macro of a header their includers include first.
- `system-macros-linux.txt`, `system-macros-freebsd.txt` and `system-macros-windows.txt`: OpenSSL's system headers
  on each platform as its C build finds them (kpp's programs/factorio/system-macros.py; MinGW-w64's on Windows), and
  `import-differences-linux.txt` and `import-differences-windows.txt`, the calls of functions kpp's C import declares
  otherwise than the platform's build (it reads glibc with `_GNU_SOURCE`; Windows' memcpy and memmove name a
  parameter otherwise), each with what the converted code does.
- `source-edits.txt`: 95 hand edits of upstream's C before the converter reads it, each with its reason. In short:
  - the 11 that call [instructions/](#instructions), under `KPP_INSTRUCTIONS`;
  - names for three types of callbacks that give or take an `OSSL_TIME` (internal/time.h's `OSSL_TIME_NOW_FN` and the
    two beside it), which eight functions of QUIC take: a function type written in an `extern "C"` function's
    parameters is a C function's, to which no kpp function converts that gives or takes a struct by value;
  - the AF_ALG engine (e_afalg.c and its header, e_afalg.h, which names Linux's AIO types), Linux's, and the
    /dev/crypto engine (e_devcrypto.c), FreeBSD's, each empty on the other platform, whose configuration.h has its
    `OPENSSL_NO_` macro, and include/crypto/engine.h's declarations of their functions under the same `#if` lines as
    their caller's, crypto/init.c;
  - where the C build's result depends on what a compile included before a header, which the converter, converting
    each header once, cannot follow (internal/constant_time.h's `BN_ULONG` functions, e_os2.h's `OSSL_SSIZE_MAX`,
    bio.h's `BIO_ADDRINFO`, thread_posix.c's late `_GNU_SOURCE`);
  - GCC's format checks of `BIO_printf` and its kin, attributes that change no code;
  - x86's 1-byte-aligned block type in aes_ige.c (the `memcpy` of every other architecture), glibc's GNU statement
    expression in `IN6_IS_ADDR_V4MAPPED` (its strict C definition), and the 128-bit integers that poly1305.c,
    curve25519.c, bn_div.c, bn_local.h and curve448 test for (taken as missing: their 64-bit code);
  - `NON_EMPTY_TRANSLATION_UNIT`'s dummy pointer; internal/list.h's debug member and the red-black tree's links that
    quic_strm_reas.c asserts, which a C build with `NDEBUG` (this one) neither keeps nor checks, and which kpp's
    always-compiled assert would read; two names the program declares too (LPdir_unix.c's struct, cipher_sm4_xts.h's
    stream type), a cast of a postfix expression written as C reads it (seed_local.h), and two asserts of `NULL` as
    `0`;
  - on Windows, what a header gives where its includer included `<windows.h>` or Winsock first, which the converter
    reads with the header alone (crypto.h's thread types, async.h's `OSSL_ASYNC_FD`, rand.h's `RAND_screen` and
    `RAND_event`, bio_sock.c's winsock.h after winsock2.h), and e_os.h's MSVC names of POSIX's file functions
    (`_open`, `_stat`), which the code calls by their POSIX names, as OpenSSL's MinGW build does (MinGW-w64's headers,
    which kpp's C import reads, declare them so); MSVC's `__int64` and `UI64` as the generic `long long` and `ULL`;
    the CryptoAPI engine's windows.h and wincrypt.h for the engine alone; the casts that C makes and kpp asks for
    (ioctlsocket's `u_long*`, InterlockedExchange64's `LONG64 volatile*`, and in tsan_assist.h's `tsan_add` those to
    the pointers of `_InterlockedExchangeAdd` and `_InterlockedExchangeAdd64`); LPdir_win.c's struct, as
    LPdir_unix.c's; and quic_reactor.c's `SIO_UDP_NETRESET`, which MinGW-w64's headers have not;
  - where Windows' text and Linux's and FreeBSD's are made one: a name that is OpenSSL's macro on one platform and a
    function or a system header's macro on another (async's fibre operations, quic_reactor.c's `INVALID_SOCKET`), or a
    macro of a string (info.c's `DSO_EXTENSION`), made one name or an `#if` group on every platform; hashtable.c's
    `__CLANG__`, which no compiler defines, as clang's `__clang__`; and three statements that the merge cuts wrong
    around an `#if` group (bio_addr.c's `else if` link of AF_UNIX and its AI_PASSIVE group across two blocks,
    rio_notifier.c's two do-whiles whose condition is each platform's), each written as C reads it.

## Tests

`kpp --test` here runs:

- `tests/KnownAnswers.kpp`: the interface as a program calls it, each result against a published check value: SHA-1,
  SHA-256 and SHA-512 of "abc" (FIPS 180-2), HMAC-SHA-256 (RFC 4231's test case 2) and AES-128 (FIPS-197's appendix
  C.1); an address as text; and its headers' macros by their names: constants, a TLS context's settings, a memory BIO,
  a raised error's place and a stack of names.
- `tests/Instructions.kpp`: the code of [instructions/](#instructions) beside OpenSSL's C code for the same, which it
  runs by taking the instructions away: AES in ECB, CBC, CTR and GCM, with keys of the three sizes and every length up
  to 300 bytes, SHA-256 of every length up to 700, and the schedules of AES's keys. On a processor without the
  instructions both are the C code.
- OpenSSL's own tests: its test programs (upstream's `test/*.c`) converted to kpp with testutil, its test framework,
  each test that a program's `setup_tests` registers a kpp test (`ADD_TEST`'s, and `ADD_ALL_TESTS`', whose kpp test
  runs all its cases), in a suite for each run of a program. So far 398 runs of 214 programs, 2,416 tests: the runs
  that C's `make test` makes whose arguments name upstream's files and directories, such as evp_test's
  `test/recipes/30-test_evp_data/` files, with the environment their recipe gives them (`TEST_CERTS_DIR`, an
  `OPENSSL_CONF` of their own).

They pass on Linux, x86-64 and arm64, and on FreeBSD 14.3, debug and release: 2,431 tests. The repository's CI runs them
with kpp's latest release. On x86-64 Linux (`.github/workflows/linux.yml`) the release build runs them a second time
without the processor's instructions, a build with the address, leak and undefined behaviour sanitizers runs them once
more, and `kpp publish` writes the release into a store of the run's own. For FreeBSD (`.github/workflows/freebsd.yml`)
kpp builds them on Linux and a FreeBSD 14.3 virtual machine runs them from the checkout, as kpp's own CI runs its
libraries' tests there.

On Windows the tests are KnownAnswers.kpp's and Instructions.kpp's: OpenSSL's tests' runner starts its runs' processes
with fork and execv and talks to them through pipes, and tests/OpenSSLTests.kpp and tests/Programs.kpp are Linux's and
FreeBSD's (their `requires`). They build for windows-gnu (llvm-mingw, on Linux), debug and release, and the repository's
CI runs them on Windows (`.github/workflows/windows.yml`, with kpp's latest release, which must be kpp 0.2.3296 or
later: build.kpp's `minimumKpp`).

### OpenSSL's tests

- `convert/tests/`: the recipe of their conversion, which convert.py runs after the library's, with the library's
  sources: `sources.txt`, its 272 files (the programs, testutil, `test/helpers/` and the headers they include, with
  apps/lib's opt.c, apps_ui.c and cmp_mock_srv.c, which testutil and the CMP tests use); `private-names.txt`, the
  functions each program defines (`setup_tests`, `cleanup_tests`, `global_init`, `test_get_options`), renamed with its
  file's name, so that the 214 programs are one kpp program; `written-out-macros.txt`, testutil's `TEST_` macros, which
  stringize their arguments, and the tests' macros whose expansions the conversion reads (tables' braces, switches,
  functions' heads, and the strings radix's scripts give as a `void*`); `source-edits.txt`, 29 edits, each with its
  reason (testutil's driver.c gains the functions the kpp tests run one program's tests with, GCC's format checks go, a
  few lines that C never reads or reads otherwise, three for Windows' build: driver.c's arguments as the run's own, not
  the process's command line again, helper.c's `_timezone` through the C runtime's function, and opt.c's wide name to
  `GetFileAttributesW`, and the rest so that Windows' text is one with Linux's and FreeBSD's: `chdir` and `strdup` by
  their POSIX names, conf_include_test.c's `DIRSEP` an array of each platform's, quictestlib.c's two do-whiles with
  their conditions computed in their bodies, and rio_poll_builder_test.c's result returned after its `#if` group, where
  Windows' branch returned it); `defines.txt`, the `-D` flags C's build gives provider_test's files (its test provider
  built in); and `undefined.txt`, `in-place-includes.txt` and `includes.txt`. The same passes follow: 557 literal `0`s
  written `nullptr`, 587 names kept with `[[maybe_unused]]`; the tests build with `src/`, debug and release.
- `tests/Programs.kpp`: the runs as C's `make test` makes them (from its log, `make test V=1`, and the environment
  each run had): each run's program, its directory below the build tree, its arguments and its environment where it
  is its own; then a suite for each run, a kpp test for each test of its program, as the C build lists them
  (`PROGRAM -list`).
- `tests/OpenSSLTests.kpp` runs them as C's harness does. Each run has a process of its own, as each C program does:
  OpenSSL keeps its default library context, its random generator and its providers for a process. A run's first test
  starts the test program again for the run, which sets up as testutil's main.c does, then runs each test it is sent
  as `PROGRAM -test N` runs it, and ends the run as main.c does after the run's last test, whose result that end is
  part of. A crash or a failed assertion fails the test it happens in, and the run's next test starts the run again.
  The runs read upstream's files as C's tests read their source tree: from a scratch tree in the temporary directory,
  made as C's build tree is (`openssl-3.5.10`, a link to `upstream/openssl-3.5.10`, beside `build/`, which has the
  two files of C's build tree that runs read, `tests/build-tree/`), with the environment C's harness gives them
  (test/run_tests.pl's `OPENSSL_CONF`, `CTLOG_FILE` and the rest) and their own.
- What OpenSSL's tests print, their TAP lines and diagnostics, shows for a test that fails;
  `kpp --test -- --openssl-output` prints all of it as it is printed. `kpp --test -- --openssl-program RUN` makes one
  of Programs.kpp's runs as its C program does: all its tests, its output, its exit code.

Where the runs differ from C's: `safe_math_test_no_builtin` is safe_math_test.c, which C builds a second time without
the compiler's overflow builtins (`OPENSSL_NO_BUILTIN_OVERFLOW_CHECKING`, internal/safe_math.h's code without them);
the conversion converts a file once, as the library uses it, so this run runs safe_math_test's code, with the builtins.

Not yet here: the 215 runs whose arguments name files that their recipe makes in the run's directory first
(ssl_old_test's 141, whose certificates the `openssl` command makes, ssl_test's 60, whose configurations a Perl script
generates, and ca_internals_test's, pkcs12_api_test's and bio_readbuffer_test's), ossl_store_test's, whose argument
names a file below its `-dir`, the 9 whose C program fails (8 failures their recipes expect, and afalgtest, which needs
Linux's AF_ALG sockets, which the C baseline's machine lacked), the 10 that list no tests (`PROGRAM -list`: localetest,
provider_test's `-loaded` and rdcpu_sanitytest register none in the C baseline, memleaktest's and ssl_old_test's lists
fail), the 7 runs of programs with their own main (aborttest, asynctest, confdump, evp_pkey_ctx_new_from_name,
versions), 3 that C's run log has none of, bioprinttest (which replaces testutil's output functions), and the 95
recipes that run the `openssl` command.

### The differential harness

`tests/harness/run.sh [OUT]` makes each of Programs.kpp's runs with upstream's C and with the port, and compares their
stdout, their stderr and their exit codes. The C is upstream's release with the recipe's source edits
(`convert/source-edits.txt` and `convert/tests/source-edits.txt`) and the harness's own edits of C's main
(`tests/harness/c-edits.txt`), built by OpenSSL's own build as above (linux-x86_64-clang, no-asm no-shared no-dso
no-module, `-DPEDANTIC -D__STDC_NO_ATOMICS__`, and `_GNU_SOURCE`, as kpp's import reads glibc). The kpp tests' program
makes each run both ways, in the same scratch tree, directory and environment and with the same arguments:
`--openssl-program RUN` with the converted program, and with `--openssl-c DIR` the C build's. The port makes each run
twice: with the processor's instructions, [instructions/](#instructions), and without them, the converted C code in
their place. The outputs must be the same as C's but for what differs from one process to the next in C too
(`tests/harness/compare.py`): the directories of the source files that messages name (the conversion's `__FILE__` is
the file's name), the scratch tree's name, the thread's number that starts each line of OpenSSL's error output, and the
addresses that some tests print. The runs have one seed of testutil's `test_random` (`OPENSSL_TEST_RAND_SEED`), and the
C runs are made twice: a run whose C output varies from one time to the next (its random keys and nonces, its threads'
order) is compared by its TAP results and its exit code.

On Linux, debug and release, with the instructions and without, all 398 runs give C's output, about 71,500 lines, and
C's exit codes; 7 of them vary in C and are compared by their results. The harness runs on Linux.

`OUT/c-harness` (`build/harness/` by default) is the C build's libcrypto and libssl whole, the program whose coverage
tools/ports/plant.py reads.

### Planted bugs

How much of the conversion the harness checks: kpp's
[tools/ports/plant.py](https://github.com/kovarex/kpp/blob/master/tools/ports/README.md#planted-bugs) changes one
operator at a time on a line of `src/` that is a line of upstream's C that the harness runs, and makes the harness's
runs with the changed port. Seed 808's 40 bugs (`python tools/ports/plant.py PORT 40 808`, in kpp's repository): 30
caught, 10 survived; seed 909's: 27 caught, 13 survived; each built. Their outputs are in `tests/harness/planted/`.
The two runs found 10,919 and 10,921 such places: the C runs whose paths vary from one run to the next (their random
keys, their threads' order) reach a few lines or not, so a seed's picks can differ from one run of plant.py to the
next. With each survivor, all 398 runs print what upstream's C prints.

Seed 808's survivors:

- 5 that change nothing OpenSSL does:
  - `<= 0` made `< 0` where the value is never 0: `i2d_X509_AUX`'s second encoding of what its first measured, and
    `ossl_asn1_enc_save`'s length of an encoding, where a length of 0 fails all the same (`CRYPTO_malloc(0)`);
  - `> 1` made `>= 1` on `tls1_cipher`'s explicit IV, whose length is 0, 8 or 16, and `> 0` made `>= 0` on
    `MDC2_Update`'s remainder, whose 0 copies nothing into an empty block;
  - `ossl_ec_GFp_simple_points_make_affine` made to return before it converts the points (`num == 0` made `!=`): they
    stay projective, which makes the additions that follow slower, with the same results.
- 4 on error paths that OpenSSL's tests do not take: `ASN1_STRING_to_UTF8` given a string type above 30 (`||` made
  `&&`), a CMS signer's attributes against cms_att.c's rules (`||` made `&&`), `EVP_PKEY_keygen_init` failing for a
  TLS group (`<= 0` made `< 0`), and a QUIC stream object given to a function for a connection, a listener or a
  domain (`expect_quic_as`'s `QCTX_AUTO_S` test made `==`).
- 1 a certificate the tests lack: the code-signing purpose's check that Key Usage is critical, where that extension
  is the certificate's first (`i_ext >= 0` made `> 0`).

Seed 909's survivors:

- 4 that change nothing OpenSSL does: `>` made `>=` where both sides then give the same value
  (`X509v3_add_ext`'s index past the end, the datagram pair's ring buffer length, the base64 BIO's block), and
  tls_pad.c's start of its constant-time scan for the MAC one byte earlier in a record of exactly the MAC's size and
  257 bytes (`+ 1` made `+ 2`): the scan finds the same MAC from either start.
- 1 that leaks: TLS 1.3's HKDF label (`prov_tls13_hkdf_expand`'s packet) left unfinished (`||` made `&&` before
  `WPACKET_finish`), the label the same; the tests do not look for leaks.
- 3 on error paths that the tests do not take: `EVP_PKEY_Q_keygen`'s `EVP_PKEY_keygen_init` returning 0 (`> 0` made
  `>= 0`), a GCM tag asked for while decrypting or longer than 16 bytes (`||` made `&&`), and scrypt's `r` or `p`
  above `UINT32_MAX` (`||` made `&&`).
- 5 that need what the tests lack: an HTTP response of status 400 (`<` made `<=`); `ASN1_STRING_print` of a string
  whose length is a multiple of 80 (`n > 0` made `>=`, which then writes 0 bytes and fails); a QUIC server's further
  connection IDs after it binds the one the client chose (`++` made `--`: it can make none); and two that runs not
  here yet test: a TLS renegotiation's renegotiation_info from the server (`||` made `&&`: sslapitest's and
  ssl_test's renegotiations), and a configuration with `.pragma dollarid:on` (`==` made `!=`: confdump's).

## Known gaps

- Some macros of the public headers have no name in kpp, 1,668 on Linux, as no function or constant can be what they
  are:
  - lists: the 1,374 `OBJ_` ones, the numbers of an object's identifier, for which a program uses the object's `NID_`
    constant (`openssl::OBJ_nid2obj(openssl::NID_sha256)`), and initializers such as `OSSL_PARAM_int(key, address)`, for
    which it calls `openssl::OSSL_PARAM_construct_int(key, address)`;
  - those that make a name or a string of an argument: `STACK_OF(X509)`, which is `openssl::stack_st_X509`,
    `OPENSSL_assert(condition)`, and those that write declarations (`DEFINE_STACK_OF`, `DECLARE_ASN1_FUNCTIONS`,
    `ASN1_SEQUENCE`);
  - those that take a type (`ASN1_dup_of`), and `ERR_raise_data`, which takes any number of arguments: a program calls
    `openssl::ERR_raise(library, reason)`, or the three functions of the macro's text, `openssl::ERR_new`,
    `openssl::ERR_set_debug` and `openssl::ERR_set_error`.
- `strtoul`'s C23 behaviour: kpp's C import reads glibc with `_GNU_SOURCE`, whose `strtoul` takes a `0b` prefix in
  base 0, so a configuration value such as `0b11` reads 3 where OpenSSL's C build reads 0 (`OPENSSL_strtoul`: record
  padding, the string table's, the string mask's and the address family's values; import-differences-linux.txt).
- `GET_REF` is a relaxed load (`__STDC_NO_ATOMICS__`, above).
- `OpenSSL_version(OPENSSL_PLATFORM)` is `platform: kpp`, and the compiler flags it reports are `kpp`.
- On FreeBSD, `OpenSSL_version(OPENSSL_ENGINES_DIR)` and `OPENSSL_MODULES_DIR` name Linux's `lib64` directories, where
  FreeBSD's C build names `/usr/local/lib/engines-3` and `/usr/local/lib/ossl-modules`: the converted code has one text
  of them (no engine or module is loaded from them here). So does Windows', and its `OPENSSLDIR`, where OpenSSL looks
  for openssl.cnf and the default certificates, is `/etc/ssl` too.
- The differential harness runs on Linux: on FreeBSD the tests run, and no run is compared with C's there.
- On Windows, OpenSSL's tests do not run (above), the harness neither, and no Windows C build is compared: the port
  builds there, and its known-answer tests are all that runs. The CryptoAPI engine and the Windows certificate store
  are left out (`no-capieng no-winstore`).
- `include/openssl/configuration.h` is Linux's, as a release's C headers are one set: C code built with a program for
  FreeBSD or Windows reads Linux's engine macros, `OPENSSL_NO_DEVCRYPTOENG` and not `OPENSSL_NO_AFALGENG` (nor
  Windows' `OPENSSL_NO_CAPIENG` and `OPENSSL_SYS_WIN64A`).
