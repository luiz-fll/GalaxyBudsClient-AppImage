using System;
using System.IO;
using System.Linq;

namespace GalaxyBudsClient.Platform.Linux;

public class DesktopServices : BaseDesktopServices
{
    private static string AutostartFile => $"{Environment.GetEnvironmentVariable("HOME")}/.config/autostart/galaxybudsclient.desktop"; 

    private static string Self => Environment.GetEnvironmentVariable("APPIMAGE") is { Length: > 0 } appImage
        ? QuoteExecArgument(appImage)
        : string.Join(' ', File.ReadAllText("/proc/self/cmdline")
            .Split('\0', StringSplitOptions.RemoveEmptyEntries)
            .Where(arg => arg != "/StartMinimized")
            .Select(QuoteExecArgument));
        
    /* Desktop Entry Exec quoting: reserved characters inside double quotes plus field-code '%' literals. */    
    private static string QuoteExecArgument(string argument)
    {
        var quoted = "\"" + argument
            .Replace("\\", "\\\\")
            .Replace("\"", "\\\"")
            .Replace("`", "\\`")
            .Replace("$", "\\$")
            .Replace("%", "%%") + "\"";

        return quoted.Replace("\\", "\\\\");
    }
        
    public override bool IsAutoStartEnabled
    {
        get => File.Exists(AutostartFile);
        set
        {
            if (PlatformUtils.IsRunningInFlatpak)
            {
                // No access to ~/.config/autostart from within the sandbox; the caller keeps track of the state
                _ = BackgroundPortal.RequestAutoStartAsync(value);
                return;
            }

            var directory = Path.GetDirectoryName(AutostartFile);
            if (directory != null && Directory.Exists(directory))
            {
                Directory.CreateDirectory(directory);
            }
            
            if (value)
            {
                File.WriteAllText(
                    AutostartFile,
                    $"""
                     [Desktop Entry]
                     Exec={Self} /StartMinimized
                     Name=GalaxyBudsClient
                     StartupNotify=false
                     Terminal=false
                     Type=Application
                     X-GNOME-Autostart-Delay=10
                     X-GNOME-Autostart-enabled=true
                     X-KDE-autostart-after=panel
                     X-KDE-autostart-phase=2
                     X-MATE-Autostart-Delay=10
                     """
                );
            }
            else
            {
                File.Delete(AutostartFile);
            }
        }
    }
}