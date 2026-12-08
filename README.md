# OpenSSL for kpp

[OpenSSL](https://www.openssl.org) 3.5.10, the long-term-support release of the TLS and cryptography library by the
OpenSSL Project, converted to [kpp](https://github.com/kovarex/kpp) by kpp's converter: a port. This is an altered
version of OpenSSL, not the original: its C sources were converted to kpp, as described below. OpenSSL's licence is in
[LICENSE](LICENSE), the port's own files' in [LICENSE-kpp](LICENSE-kpp).

**The port is meant for Linux and FreeBSD** (x86-64), where programs use OpenSSL; it is not meant for Windows. Its
conversion is made for Linux; FreeBSD's is next (build.kpp's `targets()` names the platforms converted).

```kpp
// build.kpp
project.use("openssl", "3.5.10");

// a program
u8 digest[32];
unsigned int length = 0;
openssl::EVP_Digest("abc", 3, digest, &length, openssl::EVP_sha256(), nullptr);
```

The library is scoped ([kpp's design.md](https://github.com/kovarex/kpp/blob/master/docs/design.md) 16): a program
writes its names `openssl::EVP_sha256`, `openssl::SSL_CTX_new`, `openssl::EVP_MD_CTX`. Its C functions keep their C
names, which C code built with the program calls through `include/openssl/` (the library's C include directory,
`cInclude("include")`), as C code calls C OpenSSL.

## What a release holds, and this repository

A release (`kpp publish`) holds build.kpp, `src/` (the converted kpp), `include/openssl/` (OpenSSL's 142 public
headers as `make install` installs them: upstream's 114 and the 28 its build generates, unchanged), this README,
LICENSE and LICENSE-kpp. The repository also keeps:

- `upstream/`: the files of upstream's release that the conversion and the tests read (the library's 1,588, the
  tests' 906, their sources and the data files their runs name, and its LICENSE.txt and README.md), unchanged, and
  `upstream.json`: the release's URL, its archive's SHA-256
  (`809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`, as `upstream()` in build.kpp gives it) and
  each file's SHA-256.
- `convert/`: the recipe of the conversion (kpp's converter reads it: its `--overrides`), `convert/generated/`, the
  files OpenSSL's build generates before it compiles, which the conversion reads beside upstream's, and
  `convert/tests/`, the recipe of the tests' conversion.
- `tests/`: the port's tests (`kpp --test` here, below), OpenSSL's own converted into `tests/converted/`.

## How src/ was made

kpp's [tools/ports/convert.py](https://github.com/kovarex/kpp/blob/master/tools/ports/README.md) made it from
`upstream/` and `convert/`, with kpp 0.2.2357 (the version build.kpp's `converter` names), run in kpp's repository:

```
python tools/ports/convert.py PORT --target linux
```

Its converter (its C rules: `kpp --convert --c-sources`) converted OpenSSL's libcrypto and libssl as OpenSSL's C
build compiles them for Linux (x86-64), the 1,627 files `convert/sources.txt` lists (1,109 C files and their headers),
into `src/`'s 1,665 files; then two passes, from builds for Linux: each literal `0` that is a pointer written
`nullptr` (1,082 of them, in 159 files), and every name the unused checks report kept with `[[maybe_unused]]`
(2,328). Last, the result builds for Linux, debug and release, with the unused checks on. Then it converts OpenSSL's
tests the same way into `tests/converted/` ([Tests](#tests)). `--check` with the same target makes both again and
compares: this `src/` and `tests/converted/` are what it gives.

### The C build it mirrors

```
./Configure linux-x86_64-clang no-asm no-shared no-dso no-module --openssldir=/etc/ssl
```

with `-DPEDANTIC -D__STDC_NO_ATOMICS__` added:

- `no-asm`: OpenSSL's C code everywhere, none of its assembly (AES-NI, its SHA and bignum assembly): slower than an
  `openssl` built with its assembly, the same results.
- `no-shared no-dso no-module`: one static library, the legacy provider built in (`STATIC_LEGACY`), no engines or
  providers loaded from files.
- `PEDANTIC`: no GNU inline assembly and no unaligned-access shortcuts (kpp has no type aligned below its members).
- `__STDC_NO_ATOMICS__`: refcount.h and tsan_assist.h take the GCC `__atomic_*` branch, which kpp compiles; its
  `GET_REF` is a relaxed load where the C11 branch's is an acquire load.
- `--openssldir=/etc/ssl`, where Linux and FreeBSD keep their certificates; `ENGINESDIR` and `MODULESDIR` are
  Configure's defaults, unused here (no engines or modules are loaded).

### The recipe, `convert/`

- `defines.txt`: the build's defines (above, and `OPENSSL_BUILDING_OPENSSL`, `NDEBUG`, `L_ENDIAN`, `OPENSSL_PIC`,
  `OPENSSL_USE_NODELETE`).
- `generated/`: the 50 files the build generates that the conversion reads, as `make` made them from upstream's
  templates (`include/openssl/*.h` from their `.h.in`, `configuration.h`, `opensslv.h`, the DER and parameter tables),
  except `crypto/buildinf.h`, the port's own: util/mkbuildinf.pl's output for the platform `kpp`, the compiler flags
  `kpp` and the release's date (`SOURCE_DATE_EPOCH` of 1 Dec 2026), so that `OpenSSL_version()` names no build machine.
- `undefined.txt`: the names the `#if` lines test that no build of OpenSSL here defines (other compilers, systems and
  assembly, debug switches); each was checked against the C build's preprocessing of its 1,108 compiles. The
  conversion fails on any other undefined name.
- `interface.txt`: the public headers, the library's scope.
- `written-out-macros.txt`: OpenSSL's macros written out at each use before the converter reads the code, as C expands
  them there: types and declarations a parse cannot read through a macro (`STACK_OF(X509) *chain;`, the ASN.1
  templates' `ASN1_SEQUENCE(X509_ALGOR) = { ... } ASN1_SEQUENCE_END(X509_ALGOR)`, the provider dispatch tables).
- `in-place-includes.txt`: the files that include another as their own code (the `.inc` files of the providers, des's
  ncbc_enc.c, o_dir.c's LPdir_unix.c).
- `includer-headers.txt`: headers whose `#if` lines test a macro of a header their includers include first.
- `system-macros-linux.txt`: OpenSSL's system headers on Linux as its C build finds them (kpp's
  programs/factorio/system-macros.py), and `import-differences-linux.txt`, the calls of functions kpp's C import
  declares otherwise than the build (it reads glibc with `_GNU_SOURCE`), each with what the converted code does.
- `source-edits.txt`: 34 hand edits of upstream's C before the converter reads it, each with its reason. In short:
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
    `0`.

## Tests

`kpp --test` here runs:

- `tests/KnownAnswers.kpp`: the interface as a program calls it, each result against a published check value: SHA-1,
  SHA-256 and SHA-512 of "abc" (FIPS 180-2), HMAC-SHA-256 (RFC 4231's test case 2) and AES-128 (FIPS-197's appendix
  C.1).
- OpenSSL's own tests: its test programs (upstream's `test/*.c`) converted to kpp with testutil, its test framework,
  each test that a program's `setup_tests` registers a kpp test (`ADD_TEST`'s, and `ADD_ALL_TESTS`', whose kpp test
  runs all its cases), in a suite for each run of a program. So far 398 runs of 214 programs, 2,416 tests: the runs
  that C's `make test` makes whose arguments name upstream's files and directories, such as evp_test's
  `test/recipes/30-test_evp_data/` files, with the environment their recipe gives them (`TEST_CERTS_DIR`, an
  `OPENSSL_CONF` of their own).

They pass on Linux, debug and release: 2,421 tests.

### OpenSSL's tests

- `convert/tests/`: the recipe of their conversion, which convert.py runs after the library's, with the library's
  sources: `sources.txt`, its 272 files (the programs, testutil, `test/helpers/` and the headers they include, with
  apps/lib's opt.c, apps_ui.c and cmp_mock_srv.c, which testutil and the CMP tests use); `private-names.txt`, the
  functions each program defines (`setup_tests`, `cleanup_tests`, `global_init`, `test_get_options`), renamed with
  its file's name, so that the 214 programs are one kpp program; `written-out-macros.txt`, testutil's `TEST_` macros,
  which stringize their arguments, and the tests' macros whose expansions the conversion reads (tables' braces,
  switches, functions' heads, and the strings radix's scripts give as a `void*`); `source-edits.txt`, 13 edits, each
  with its reason (testutil's driver.c gains the functions the kpp tests run one program's tests with, GCC's format
  checks go, and a few lines that C never reads or reads otherwise); `defines.txt`, the `-D` flags C's build gives
  provider_test's files (its test provider built in); and `undefined.txt`, `in-place-includes.txt` and
  `includes.txt`. The same passes follow: 554 literal `0`s written `nullptr`, 580 names kept with `[[maybe_unused]]`;
  the tests build with `src/`, debug and release.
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
versions), 3 that C's run log has none of, bioprinttest (which replaces testutil's output functions), the 95 recipes
that run the `openssl` command; and plant.py's counts of planted bugs.

### The differential harness

`tests/harness/run.sh [OUT]` makes each of Programs.kpp's runs with upstream's C and with the port, and compares their
stdout, their stderr and their exit codes. The C is upstream's release with the recipe's source edits
(`convert/source-edits.txt` and `convert/tests/source-edits.txt`) and the harness's own edits of C's main
(`tests/harness/c-edits.txt`), built by OpenSSL's own build as above (linux-x86_64-clang, no-asm no-shared no-dso
no-module, `-DPEDANTIC -D__STDC_NO_ATOMICS__`, and `_GNU_SOURCE`, as kpp's import reads glibc). The kpp tests' program
makes each run both ways, in the same scratch tree, directory and environment and with the same arguments:
`--openssl-program RUN` with the converted program, and with `--openssl-c DIR` the C build's. The outputs must be the
same but for what differs from one process to the next in C too (`tests/harness/compare.py`): the directories of the
source files that messages name (the conversion's `__FILE__` is the file's name), the scratch tree's name, the
thread's number that starts each line of OpenSSL's error output, and the addresses that some tests print. The runs
have one seed of testutil's `test_random` (`OPENSSL_TEST_RAND_SEED`), and the C runs are made twice: a run whose C
output varies from one time to the next (its random keys and nonces, its threads' order) is compared by its TAP
results and its exit code.

On Linux, debug and release, all 398 runs give C's output, 71,485 lines, and C's exit codes; 7 of them vary in C and
are compared by their results.

`OUT/c-harness` (`build/harness/` by default) is the C build's libcrypto and libssl whole, the program whose coverage
tools/ports/plant.py reads.

## Known gaps

- `strtoul`'s C23 behaviour: kpp's C import reads glibc with `_GNU_SOURCE`, whose `strtoul` takes a `0b` prefix in
  base 0, so a configuration value such as `0b11` reads 3 where OpenSSL's C build reads 0 (`OPENSSL_strtoul`: record
  padding, the string table's, the string mask's and the address family's values; import-differences-linux.txt).
- `GET_REF` is a relaxed load (`__STDC_NO_ATOMICS__`, above).
- `OpenSSL_version(OPENSSL_PLATFORM)` is `platform: kpp`, and the compiler flags it reports are `kpp`.
