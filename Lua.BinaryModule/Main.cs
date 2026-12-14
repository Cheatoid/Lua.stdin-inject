public static class Main
{
  // Entry point name must match the module name: require("mymodule") resolves
  // to this luaopen_mymodule export. Rename it if you change AssemblyName.
  [UnmanagedCallersOnly(EntryPoint = "luaopen_mymodule", CallConvs = [typeof(CallConvCdecl)])]
  public static int LuaOpen(void* L) // lua_State*; Lua bindings/interop library is coming soon
  {
    // Example: call into the native C library
    // var result = NativeLib.GreetingsNativeFunc("Cheatoid\0"u8, 1337);
    return 0;
  }
}

internal interface INativeLib
{
  double GreetingsNativeFunc(sbyte* name, double num);

  [MethodImpl(MethodImplOptions.AggressiveInlining)]
  double GreetingsNativeFunc(ReadOnlySpan<byte> name, double num)
  {
    unsafe
    {
#if EXPERIMENTAL_AVOID_PINNING
      return GreetingsNativeFunc((sbyte*)Unsafe.AsPointer(ref MemoryMarshal.GetReference(name)), num);
#else
      fixed (void* name_ = name)
        return GreetingsNativeFunc((sbyte*)name_, num);
#endif
    }
  }
}

internal static partial class NativeMethods
{
  private const string mynativelib = "mynativelib";

  [DllImport(mynativelib, CallingConvention = CallingConvention.Cdecl)]
  internal static unsafe extern double GreetingsNativeFunc(sbyte* name, double num);

  [NativeImport(mynativelib, CallingConvention = CallingConvention.Cdecl, Lazy = true)]
  internal static partial INativeLib NativeLib { get; }
}
