namespace TwinLib;

public static class Twins
{
#if REMOVE_BYVALUE_TWIN
#elif RENAME_BYVALUE_PARAM
    public static string Twin(int renamed) => "by-value";
#else
    public static string Twin(int value) => "by-value";
#endif

#if !REMOVE_IN_TWIN
    public static string Twin(in int value) => "in";
#endif

#if REMOVE_UNIQUE
#elif RENAME_UNIQUE_PARAM
    public static string Unique(int renamed) => "unique";
#else
    public static string Unique(int value) => "unique";
#endif

#if !REMOVE_BYVALUE_REF_TWIN
    public static string Pair(int value) => "by-value";
#endif
    public static string Pair(ref int value) => "ref";

#if !REMOVE_BYVALUE_OUT_TWIN
    public static string Slot(int value) => "by-value";
#endif
    public static string Slot(out int value) { value = 0; return "out"; }
}
