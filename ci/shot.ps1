Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
mkdir shots -Force | Out-Null
(Get-CimInstance Win32_OperatingSystem).Caption; (Get-CimInstance Win32_VideoController).Name
$k='HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; foreach($n in 'AppsUseLightTheme','SystemUsesLightTheme'){ Set-ItemProperty $k $n 0 -Type DWord }; Set-ItemProperty $k EnableTransparency 1 -Type DWord; Start-Sleep 2
reg add 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OOBE' /v DisablePrivacyExperience /t REG_DWORD /d 1 /f | Out-Null
Get-Process | ? MainWindowTitle | % { "open: $($_.Name) | $($_.MainWindowTitle)" }
Get-Process WWAHost,CloudExperienceHost*,UserOOBEBroker,WebExperienceHost* -ErrorAction SilentlyContinue | % { "closing $($_.Name)"; $_ | Stop-Process -Force }; Start-Sleep 5
if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer; Start-Sleep 8 }
(New-Object -ComObject Shell.Application).MinimizeAll(); Start-Sleep 2
$app = Start-Process out\KVMTyper.exe -PassThru; Start-Sleep 20; $app.Refresh()
$A=[Windows.Automation.AutomationElement]; $root=$A::FromHandle($app.MainWindowHandle)
$t=$root.GetCurrentPattern([Windows.Automation.TransformPattern]::Pattern); $t.Move(200,5); $t.Resize(530,690)
$in=$root.FindFirst('Descendants',(New-Object Windows.Automation.PropertyCondition($A::AutomationIdProperty,'Input')))
$in.GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).SetValue("ip addr add 10.0.0.5/24 dev eth0`nsystemctl restart NetworkManager.service`nip route add default via 10.0.0.1`nping -c1 example.com`n"); Start-Sleep 3
$b=[Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object Drawing.Bitmap $b.Width,$b.Height; $g=[Drawing.Graphics]::FromImage($i); $g.CopyFromScreen(0,0,0,0,$i.Size); $i.Save("$PWD\shots\win-full.png"); "window $($root.Current.BoundingRectangle)"
