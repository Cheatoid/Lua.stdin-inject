public static class Main
{
  // Entry point name must match the module name: require("stdininject") resolves
  // to this luaopen_stdininject export. Rename it if you change AssemblyName.
  [UnmanagedCallersOnly(EntryPoint = "luaopen_stdininject", CallConvs = [typeof(CallConvCdecl)])]
  public static unsafe int LuaOpen(void* L) // lua_State*; Lua bindings/interop library is coming soon
  {
    // Register the stdin-injection module as the global "stdininject" table.
    // Returns nothing on the stack; the table is already assigned via lua_setglobal.
    unsafe
    {
      StdinInject.RegisterAsGlobal(L);
    }

    // Example: call into the native C library
    // var result = NativeLib.GreetingsNativeFunc("Cheatoid\0"u8, 1337);
    return 0;
  }
}

