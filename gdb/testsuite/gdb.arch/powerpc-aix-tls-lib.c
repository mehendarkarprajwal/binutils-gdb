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

/* Global-dynamic TLS variables exported from this shared library.
   The main executable accesses these (R_TLS + R_TLSM relocs), which means
   the TOC slots will be emitted in the main executable's .loader section.
   Within this library the compiler may use local-dynamic or initial-exec
   depending on flags, but the main exe always uses global-dynamic for
   cross-module symbols.  */

/* gd_var1 and gd_var2 are exported TLS variables that the main executable
   imports via global-dynamic.  They are also accessed here via local-dynamic
   so that R_TLS_LD + R_TLSML relocs appear in this library's .loader.  */
__thread int gd_var1 = 10;
__thread int gd_var2 = 20;

/* ld_only_var is a local-dynamic variable that is ONLY accessed from within
   this shared library (never referenced in the main executable).  GDB resolves
   it using the module's TLS offset within the initial-exec segment or the
   thread vector for dynamically loaded modules.  */
__thread int ld_only_var = 30;

/* Access gd_var1, gd_var2 and ld_only_var from within the library so that
   the compiler emits R_TLS_LD / R_TLSML relocs into this .so's .loader
   section.  Force local-dynamic model explicitly.  */
int
lib_set_tls_vars (int a, int b, int c)
{
  gd_var1    = a;
  gd_var2    = b;
  ld_only_var = c;
  return gd_var1 + gd_var2 + ld_only_var;
}

int
lib_get_gd_var1 (void)
{
  return gd_var1;
}

int
lib_get_gd_var2 (void)
{
  return gd_var2;
}

int
lib_get_ld_only (void)
{
  return ld_only_var;
}
