global using System;
global using System.Runtime.CompilerServices;
global using System.Runtime.InteropServices;
global using NativeInvoke;
global using NIMA = NativeInvoke.NativeImportMethodAttribute;


global using unsafe lua_CFunction = delegate* unmanaged[Cdecl]<void*, int>;
