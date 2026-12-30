; The setup program for Windows (Inno Setup 6): for this person only, so it asks for no administrator. bundle.sh calls it.
#define Name "OWO Splitter"
[Setup]
AppId={{7C1B6E0E-3C0B-4C39-9C1E-0B5F6E1D7A52}
AppName={#Name}
AppVersion={#V}
AppVerName={#Name} {#V}
AppPublisher=AP-OWO
AppPublisherURL=https://sterin32saji.github.io/owo-splitter/
VersionInfoVersion={#V}
DefaultDirName={autopf}\{#Name}
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
SetupIconFile={#Icon}
UninstallDisplayIcon={app}\owo_splitter.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir={#Out}
OutputBaseFilename={#OutName}
[Tasks]
Name: desktop; Description: "Put it on the desktop too"
[InstallDelete]
; Files of an older version do not stay between the new ones.
Type: filesandordirs; Name: "{app}\data"
Type: files; Name: "{app}\*.dll"
[Files]
Source: "{#From}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{autoprograms}\{#Name}"; Filename: "{app}\owo_splitter.exe"
Name: "{autodesktop}\{#Name}"; Filename: "{app}\owo_splitter.exe"; Tasks: desktop
[Run]
Filename: "{app}\owo_splitter.exe"; Description: "Open {#Name}"; Flags: nowait postinstall skipifsilent
[Code]
procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
  if (Step = usPostUninstall) and not UninstallSilent then
    if MsgBox('Also delete the finished songs kept in OWO Splitter and the downloaded models?' + #13#10 + 'What you saved somewhere else stays.', mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
      DelTree(ExpandConstant('{userappdata}\dev.sterin\OWO Splitter'), True, True, True);
end;
