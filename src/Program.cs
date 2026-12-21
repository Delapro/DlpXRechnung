using System;
using System.Collections.Generic;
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
#if DLP_EMBEDDED_DEPENDENCIES
            AppDomain.CurrentDomain.AssemblyResolve += ResolveEmbeddedAssembly;
#endif
#if !NETFRAMEWORK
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

 #if DLP_EMBEDDED_DEPENDENCIES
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
        // Both CLI modes use the same three resources; export preserves the original bytes.
        private static readonly string[] LicenseFiles = { "LICENSE", "NOTICE", "THIRD-PARTY-NOTICES.txt" };
        private static readonly string[] LicenseResources = { "Dlp.License.Project", "Dlp.License.Notice", "Dlp.License.ThirdParty" };

        private static byte[] ReadLicense(int index)
        {
            using (var stream = typeof(Program).Assembly.GetManifestResourceStream(LicenseResources[index]))
            {
                if (stream == null) throw new IOException("Eingebettete Lizenzdatei fehlt.");
                using (var buffer = new MemoryStream())
                {
                    stream.CopyTo(buffer);
                    return buffer.ToArray();
                }
            }
        }

        internal static void PrintLicenses()
        {
            for (int i = 0; i < LicenseFiles.Length; i++)
            {
                Console.WriteLine("\n===== " + LicenseFiles[i] + " =====");
                using (var reader = new StreamReader(new MemoryStream(ReadLicense(i)), new UTF8Encoding(false, true)))
                    Console.WriteLine(reader.ReadToEnd());
            }
        }

        internal static void ExportLicenses(string directory)
        {
            string target = Path.GetFullPath(directory);
            var contents = new byte[LicenseFiles.Length][];
            var paths = new string[LicenseFiles.Length];
            // Fail before writing anything if a target name is already in use.
            for (int i = 0; i < LicenseFiles.Length; i++)
            {
                contents[i] = ReadLicense(i);
                paths[i] = Path.Combine(target, LicenseFiles[i]);
                if (File.Exists(paths[i]) || Directory.Exists(paths[i]))
                    throw new IOException("Lizenzdatei existiert bereits: " + LicenseFiles[i]);
            }
            Directory.CreateDirectory(target);
            var created = new List<string>();
            try
            {
                for (int i = 0; i < paths.Length; i++)
                {
                    // CreateNew also prevents overwriting a file created after preflight.
                    using (var stream = new FileStream(paths[i], FileMode.CreateNew, FileAccess.Write, FileShare.None))
                    {
                        created.Add(paths[i]);
                        stream.Write(contents[i], 0, contents[i].Length);
                    }
                }
            }
            catch
            {
                foreach (var path in created)
                {
                    try { File.Delete(path); } catch (IOException) { } catch (UnauthorizedAccessException) { }
                }
                throw;
            }
        }
    }
}
