using System.Reflection;
using System.Runtime.Loader;

// Prints one line per public static method of TwinLib.Twins, with ref kinds and parameter names.
var context = new AssemblyLoadContext("dump", isCollectible: true);
var twins = context.LoadFromAssemblyPath(Path.GetFullPath(args[0])).GetType("TwinLib.Twins")!;
var signatures = twins.GetMethods(BindingFlags.Public | BindingFlags.Static | BindingFlags.DeclaredOnly)
    .Select(m => $"{m.Name}({string.Join(", ", m.GetParameters().Select(DescribeParameter))})")
    .Order(StringComparer.Ordinal);
foreach (var signature in signatures)
{
    Console.WriteLine(signature);
}
context.Unload();

static string DescribeParameter(ParameterInfo parameter)
{
    var refKind = parameter.ParameterType.IsByRef ? (parameter.IsIn ? "in " : parameter.IsOut ? "out " : "ref ") : "";
    return $"{refKind}{parameter.ParameterType.Name.TrimEnd('&')} {parameter.Name}";
}
