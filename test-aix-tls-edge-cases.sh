#!/usr/bin/env bash
# Standalone edge-case test script for 64-bit AIX TLS support in GDB.
# Run on an AIX 64-bit host with GCC and your built gdb:
#   GDB=/path/to/gdb CC=gcc ./test-aix-tls-edge-cases.sh

set -euo pipefail

GDB="${GDB:-gdb}"
CC="${CC:-gcc}"
WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/aix-tls-test.XXXXXX")"
trap 'rm -rf "${WORKDIR}"' EXIT

echo "Using GDB=${GDB}, CC=${CC}, WORKDIR=${WORKDIR}"

# ---------------------------------------------------------------------------
# 1. lib1.so: initial-exec library #1 (mod_id == 0)
# ---------------------------------------------------------------------------
cat > "${WORKDIR}/lib1.c" << 'EOF'
__thread int l1_gd1 = 10;
__thread int l1_gd2 = 20;
__thread int l1_ld  = 30;

int l1_set(int a, int b, int c) {
  l1_gd1 = a;
  l1_gd2 = b;
  l1_ld  = c;
  return l1_gd1 + l1_gd2 + l1_ld;
}
EOF

# ---------------------------------------------------------------------------
# 2. lib2.so: initial-exec library #2 (mod_id == 0)
#    - Identical TLS layout to lib1.so (same intra-module offsets).
#    - Also IMPORTS l1_gd1 from lib1.so to verify GDB does NOT confuse
#      an imported symbol in lib2's .loader with lib2's own TLS block.
# ---------------------------------------------------------------------------
cat > "${WORKDIR}/lib2.c" << 'EOF'
extern __thread int l1_gd1;

__thread int l2_gd1 = 110;
__thread int l2_gd2 = 120;
__thread int l2_ld  = 130;

int l2_set(int a, int b, int c) {
  l2_gd1 = a;
  l2_gd2 = b;
  l2_ld  = c;
  return l2_gd1 + l2_gd2 + l2_ld + l1_gd1;
}
EOF

# ---------------------------------------------------------------------------
# 3. lib3.so: initial-exec library #3 (mod_id == 0)
#    - Defines ONLY exported TLS variables, NEVER accessed inside lib3.so.
#    - Forces GDB to resolve lib3's module_offset by scanning main's .loader
#      and using lib3's own exported l_value (not main's imported l_value).
# ---------------------------------------------------------------------------
cat > "${WORKDIR}/lib3.c" << 'EOF'
__thread int l3_pad = 999;
__thread int l3_ext = 300;
EOF

# ---------------------------------------------------------------------------
# 4. libdl.so: dynamically loaded via dlopen() (mod_id > 0)
# ---------------------------------------------------------------------------
cat > "${WORKDIR}/libdl.c" << 'EOF'
__thread int dl_var1 = 700;
__thread int dl_ld   = 800;

int dl_set(int a, int b) {
  dl_var1 = a;
  dl_ld   = b;
  return dl_var1 + dl_ld;
}
EOF

# ---------------------------------------------------------------------------
# 5. main.c: local-exec + all 3 initial-exec libs + dlopen + worker thread
# ---------------------------------------------------------------------------
cat > "${WORKDIR}/main.c" << 'EOF'
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

__thread int main_le1 = 1;
__thread int main_le2 = 2;

extern __thread int l1_gd1;
extern __thread int l2_gd1;
extern __thread int l3_ext;

extern int l1_set(int, int, int);
extern int l2_set(int, int, int);

typedef int (*dl_set_fn)(int, int);
static dl_set_fn p_dl_set = NULL;

volatile int sink = 0;

static void *worker(void *arg) {
  (void)arg;
  main_le1 = 1001;
  main_le2 = 1002;
  l1_set(1011, 1012, 1013);
  l2_set(1021, 1022, 1023);
  l3_ext = 1031;
  if (p_dl_set)
    p_dl_set(1041, 1042);

  sink = main_le1 + l1_gd1 + l2_gd1 + l3_ext; /* BP_WORKER */
  return NULL;
}

int main(void) {
  main_le1 = 11;
  main_le2 = 12;
  l1_set(21, 22, 23);
  l2_set(31, 32, 33);
  l3_ext = 41;

  const char *dl_path = getenv("TEST_DL_SO");
  void *h = dlopen(dl_path, RTLD_NOW);
  if (!h) {
    fprintf(stderr, "dlopen failed: %s\n", dlerror());
    return 1;
  }
  p_dl_set = (dl_set_fn)dlsym(h, "dl_set");
  p_dl_set(51, 52);

  sink = main_le1 + l1_gd1 + l2_gd1 + l3_ext; /* BP_MAIN */

  pthread_t t;
  pthread_create(&t, NULL, worker, NULL);
  pthread_join(t, NULL);

  dlclose(h);
  return 0;
}
EOF

# Build shared libraries
"${CC}" -g -gdwarf -maix64 -fPIC -c "${WORKDIR}/lib1.c"  -o "${WORKDIR}/lib1.o"
"${CC}" -g -gdwarf -maix64 -shared -Wl,-bexpall "${WORKDIR}/lib1.o"  -o "${WORKDIR}/lib1.so" -lpthread

"${CC}" -g -gdwarf -maix64 -fPIC -c "${WORKDIR}/lib2.c"  -o "${WORKDIR}/lib2.o"
"${CC}" -g -gdwarf -maix64 -shared -Wl,-bexpall "${WORKDIR}/lib2.o"  "${WORKDIR}/lib1.so" -o "${WORKDIR}/lib2.so" -lpthread

"${CC}" -g -gdwarf -maix64 -fPIC -c "${WORKDIR}/lib3.c"  -o "${WORKDIR}/lib3.o"
"${CC}" -g -gdwarf -maix64 -shared -Wl,-bexpall "${WORKDIR}/lib3.o"  -o "${WORKDIR}/lib3.so" -lpthread

"${CC}" -g -gdwarf -maix64 -fPIC -c "${WORKDIR}/libdl.c" -o "${WORKDIR}/libdl.o"
"${CC}" -g -gdwarf -maix64 -shared -Wl,-bexpall "${WORKDIR}/libdl.o" -o "${WORKDIR}/libdl.so" -lpthread

# Build main executable
"${CC}" -g -gdwarf -maix64 "${WORKDIR}/main.c" \
  "${WORKDIR}/lib1.so" "${WORKDIR}/lib2.so" "${WORKDIR}/lib3.so" \
  -o "${WORKDIR}/main" -lpthread

BP_MAIN=$(grep -n "BP_MAIN" "${WORKDIR}/main.c" | cut -d: -f1)
BP_WORKER=$(grep -n "BP_WORKER" "${WORKDIR}/main.c" | cut -d: -f1)

cat > "${WORKDIR}/gdb.cmd" << EOF
set pagination off
set environment TEST_DL_SO ${WORKDIR}/libdl.so
break main.c:${BP_MAIN}
break main.c:${BP_WORKER}
run
printf "MAIN: main_le1=%d main_le2=%d l1_gd1=%d l1_ld=%d l2_gd1=%d l2_ld=%d l3_ext=%d dl_var1=%d dl_ld=%d\n", main_le1, main_le2, l1_gd1, l1_ld, l2_gd1, l2_ld, l3_ext, dl_var1, dl_ld
continue
printf "WORKER: main_le1=%d main_le2=%d l1_gd1=%d l1_ld=%d l2_gd1=%d l2_ld=%d l3_ext=%d dl_var1=%d dl_ld=%d\n", main_le1, main_le2, l1_gd1, l1_ld, l2_gd1, l2_ld, l3_ext, dl_var1, dl_ld
continue
EOF

OUT="$("${GDB}" -batch -x "${WORKDIR}/gdb.cmd" "${WORKDIR}/main")"
echo "${OUT}"

EXPECTED_MAIN="MAIN: main_le1=11 main_le2=12 l1_gd1=21 l1_ld=23 l2_gd1=31 l2_ld=33 l3_ext=41 dl_var1=51 dl_ld=52"
EXPECTED_WORKER="WORKER: main_le1=1001 main_le2=1002 l1_gd1=1011 l1_ld=1013 l2_gd1=1021 l2_ld=1023 l3_ext=1031 dl_var1=1041 dl_ld=1042"

FAIL=0
if ! echo "${OUT}" | grep -Fq "${EXPECTED_MAIN}"; then
  echo "FAIL: main thread TLS mismatch (expected: ${EXPECTED_MAIN})"
  FAIL=1
fi
if ! echo "${OUT}" | grep -Fq "${EXPECTED_WORKER}"; then
  echo "FAIL: worker thread TLS mismatch (expected: ${EXPECTED_WORKER})"
  FAIL=1
fi

if [ "${FAIL}" -eq 0 ]; then
  echo "PASS: all AIX 64-bit TLS edge cases passed."
fi
exit "${FAIL}"

