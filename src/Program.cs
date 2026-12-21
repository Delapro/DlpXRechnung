using System;
using System.IO;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Text;

namespace DlpXRechnung
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            Console.OutputEncoding = new UTF8Encoding(false);
#if NETFRAMEWORK
            AppDomain.CurrentDomain.AssemblyResolve += ResolveEmbeddedAssembly;
#else
            Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
#endif
            return Run(args);
        }

        // The resolver must be installed before the JIT sees any library types.
        [MethodImpl(MethodImplOptions.NoInlining)]
        private static int Run(string[] args)
        {
            return Cli.Run(args);
        }

 #if NETFRAMEWORK
        private static Assembly ResolveEmbeddedAssembly(object sender, ResolveEventArgs args)
        {
            var requested = new AssemblyName(args.Name);
            if (requested.Name.EndsWith(".resources", StringComparison.OrdinalIgnoreCase)) return null;
            foreach (var existing in AppDomain.CurrentDomain.GetAssemblies())
                if (existing.FullName == requested.FullName) return existing;
            using (var stream = typeof(Program).Assembly.GetManifestResourceStream("Dlp.Dep." + requested.Name + ".dll"))
            {
                if (stream == null) return null;
                using (var buffer = new MemoryStream())
                {
                    stream.CopyTo(buffer);
                    return Assembly.Load(buffer.ToArray());
                }
            }
        }

#endif
        internal static void PrintLicenses()
        {
            foreach (var name in typeof(Program).Assembly.GetManifestResourceNames())
                if (name.StartsWith("Dlp.License", StringComparison.Ordinal))
                    using (var stream = typeof(Program).Assembly.GetManifestResourceStream(name))
                    using (var reader = new StreamReader(stream, Encoding.UTF8)) Console.WriteLine(reader.ReadToEnd());
        }
    }
}
