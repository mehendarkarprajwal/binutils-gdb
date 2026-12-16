/* Copyright (C) 2026 Free Software Foundation, Inc.

   This file is part of GDB.

   This program is free software; you can redistribute it and/or modify
   it under the terms of the GNU General Public License as published by
   the Free Software Foundation; either version 3 of the License, or
   (at your option) any later version.

   This program is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
   GNU General Public License for more details.

   You should have received a copy of the GNU General Public License
   along with this program.  If not, see <http://www.gnu.org/licenses/>.  */

/* This test exercises all four XCOFF TLS models on 64-bit AIX:
   - local-exec (variables in the main executable, TP-relative offset)
   - initial-exec (R_TLS_IE in which the compiler uses this for extern __thread
                   variables in the main exe when linked without -brtl)
   - global-dynamic (R_TLS + R_TLSM for cross-module access to variables
                     in a shared library)
   - local-dynamic (R_TLS_LD + R_TLSML for within-module access inside the
                    shared library; also exercises ld_only_var which is never
                    accessed in the main executable)  */

/* local-exec TLS variables: defined in the main executable.  */
__thread int le_var1 = 100;
__thread int le_var2 = 200;

/* Declaration of TLS variables from the shared library.
   The compiler uses global-dynamic model for these cross-module accesses,
   emitting R_TLS + R_TLSM pairs in the .loader section.  */
extern __thread int gd_var1;
extern __thread int gd_var2;
/* ld_only_var is intentionally NOT declared here; we only look it up via
   GDB's symbol lookup to verify that GDB can access variables defined solely
   within a shared library.  */

extern int lib_set_tls_vars (int, int, int);
extern int lib_get_gd_var1 (void);
extern int lib_get_gd_var2 (void);
extern int lib_get_ld_only (void);

volatile int sink;

int
main (void)
{
  /* Set local-exec variables to known values.  */
  le_var1 = 11;
  le_var2 = 22;

  /* Access cross-module globals -- forces R_TLS + R_TLSM into the main
     executable's .loader section for gd_var1 and gd_var2.  */
  gd_var1 = 33;
  gd_var2 = 44;

  /* Call into the library so the library-side TLS is initialised.  This
     also exercises the local-dynamic model inside the shared library (the
     compiler will use R_TLS_LD for within-module accesses to gd_var1,
     gd_var2, and ld_only_var inside the .so).  */
  lib_set_tls_vars (33, 44, 55);

  sink = le_var1 + le_var2 + gd_var1 + gd_var2; /* breakpoint here */

  return sink;
}
