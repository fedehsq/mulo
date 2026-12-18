; The Windows installer, built by .github/workflows/release.yml with Inno Setup
; 6.7.1 (pinned there; this script relies on 6.3+, which reads it as UTF-8
; without a BOM and knows `x64compatible`):
;
;   ISCC.exe /DMuloVersion=<version> /DStageDir=<folder> /DLicenseTxt=<file> /O<output dir> mulo.iss
;
; <folder> is the release zip's own folder: the build's Release folder without
; zlib.dll, plus LICENSE, NOTICE and licenses\. The installer and the zip ship
; the same files. <file> is a copy of LICENSE named LICENSE.txt, outside that
; folder: the wizard shows it, and InfoBeforeFile takes a .txt or an .rtf.
;
; Per-user, into %LOCALAPPDATA%\Programs\Mulo: no administrator, no UAC
; prompt. The app writes nothing next to Mulo.exe at run time (the engine's
; data is %APPDATA%\Mulo\amule, the secrets %APPDATA%\com.fedeveloper\Mulo, the
; copies Downloads\Mulo), so the uninstaller removes only what it installed and
; leaves all of that in place.
;
; The name is «Mulo.» only where it stands alone: the Apps list
; (UninstallDisplayName). AppName and AppVerName feed the wizard's sentences
; («Welcome to the [name] Setup Wizard», «This will install [name/ver]…», the
; uninstaller's «…remove %1…»), where the dot reads as a full stop, so there
; the name is «Mulo», as on the Start menu shortcut (CLAUDE.md, The product
; name has one spelling).

#ifndef MuloVersion
  #error Pass the version: /DMuloVersion=<version>
#endif
#ifndef StageDir
  #error Pass the folder to install: /DStageDir=<folder>
#endif
#ifndef LicenseTxt
  #error Pass the licence to show: /DLicenseTxt=<file>
#endif

[Setup]
; Fixed for good: it is what makes a new version replace the old one in place.
AppId={{BC0B9986-619E-4132-BB9B-A8DCBA27A30E}
AppName=Mulo
AppVersion={#MuloVersion}
AppVerName=Mulo {#MuloVersion}
; Runner.rc's CompanyName.
AppPublisher=com.fedeveloper
AppPublisherURL=https://github.com/fedehsq/mulo
AppSupportURL=https://github.com/fedehsq/mulo/issues
AppUpdatesURL=https://github.com/fedehsq/mulo/releases
PrivilegesRequired=lowest
; With PrivilegesRequired=lowest {autopf} is %LOCALAPPDATA%\Programs. The
; folder has no dot: a file name cannot end with one on Windows.
DefaultDirName={autopf}\Mulo
; No folder page: [InstallDelete] below empties {app}, so {app} must be a
; folder only this installer fills. It is DefaultDirName, or the folder of
; the previous install (UsePreviousAppDir, on by default), which came from
; here too. An explicit /DIR= on the command line can still choose another:
; PrepareToInstall, in [Code], refuses one that already holds files.
DisableDirPage=yes
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; The GPL is shown, not accepted: it does not need accepting to run the
; program (GPL-3.0, section 9), and LicenseFile would ask for «I accept».
InfoBeforeFile={#LicenseTxt}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Mulo.exe
UninstallDisplayName=Mulo.
OutputBaseFilename=Mulo-{#MuloVersion}-windows-setup
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
; The running app is handled in [Code] instead: Restart Manager cannot ask the
; windowless engine to close, and its docs describe it for Setup only.
CloseApplications=no
ShowLanguageDialog=auto

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"

[CustomMessages]
en.AppRunning=The app is still open, possibly hidden in the notification area (^ next to the clock). Right-click its icon, choose Quit, then choose Retry.
it.AppRunning=L'app è ancora aperta, forse nascosta nell'area di notifica (^ accanto all'orologio). Fai clic destro sulla sua icona, scegli Esci, poi scegli Riprova.
en.AppStillRunning=The app is still open: its files cannot be replaced.
it.AppStillRunning=L'app è ancora aperta: non posso sostituire i suoi file.
en.DirNotEmpty=%1 already holds files, and installing would delete them. Choose an empty folder, or install without /DIR=.
it.DirNotEmpty=%1 contiene già dei file, e l'installazione li cancellerebbe. Scegli una cartella vuota, o installa senza /DIR=.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; The app writes nothing in {app} (see the top), so everything there is a
; previous install's: emptied before the copy, a file a newer version stops
; shipping (an engine DLL, a plugin's) does not stay behind and get loaded.
; Safe only because {app} is never a folder the person picked (DisableDirPage),
; and a /DIR= that names a folder with files in it is refused (PrepareToInstall).
Type: filesandordirs; Name: "{app}\*"

[Dirs]
; The line above also deletes the previous unins000.dat, so an update starts a
; new uninstall log that no longer records that Setup created {app}, and the
; uninstaller left it behind, empty (tried on the PC, 2026-12-06). With this
; flag it always tries to remove {app}, which succeeds only once it is empty.
Name: "{app}"; Flags: uninsalwaysuninstall

[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Mulo"; Filename: "{app}\Mulo.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\Mulo"; Filename: "{app}\Mulo.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\Mulo.exe"; Description: "{cm:LaunchProgram,Mulo}"; Flags: nowait postinstall skipifsilent

[Code]
const
  // Where Setup records the previous install of this AppId (per user, as
  // PrivilegesRequired=lowest installs), the source of UsePreviousAppDir.
  UninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{BC0B9986-619E-4132-BB9B-A8DCBA27A30E}_is1';

function SameDir(const A, B: String): Boolean;
begin
  Result := CompareText(RemoveBackslashUnlessRoot(A), RemoveBackslashUnlessRoot(B)) = 0;
end;

// A folder [InstallDelete] may empty: the default one, or the one this AppId
// was installed in before. Anything else came from /DIR=.
function IsOwnDir(const Dir: String): Boolean;
var
  Previous: String;
begin
  Result := SameDir(Dir, ExpandConstant('{autopf}\Mulo'));
  if not Result then
    if RegQueryStringValue(HKEY_AUTO, UninstallKey, 'Inno Setup: App Path', Previous) then
      Result := SameDir(Dir, Previous);
end;

// Whether Dir exists and holds anything. It only reads: the refusal deletes
// nothing, and nothing in [Code] does.
function DirHoldsFiles(const Dir: String): Boolean;
var
  FindRec: TFindRec;
begin
  Result := False;
  if FindFirst(AddBackslash(Dir) + '*', FindRec) then
  try
    repeat
      Result := (FindRec.Name <> '.') and (FindRec.Name <> '..');
    until Result or not FindNext(FindRec);
  finally
    FindClose(FindRec);
  end;
end;

// Whether Mulo.exe runs from {app}. With KillEngine, it also ends every
// amuled.exe and amuleapi.exe running from {app}: once Mulo.exe is gone they
// are orphans of an app that ended without stopping them, and the app's own
// stop on Windows is the same `taskkill /T /F`. Matched by path, so another
// aMule installed elsewhere is left alone.
function ScanAppProcesses(const KillEngine: Boolean): Boolean;
var
  Locator, Service, Processes, Process: Variant;
  Prefix, Path, ExeName: String;
  I, Pid, ResultCode: Integer;
begin
  Result := False;
  Prefix := AddBackslash(ExpandConstant('{app}'));
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Service := Locator.ConnectServer('.', 'root\CIMV2');
    Processes := Service.ExecQuery('SELECT ProcessId, Name, ExecutablePath FROM Win32_Process' +
      ' WHERE Name = ''Mulo.exe'' OR Name = ''amuled.exe'' OR Name = ''amuleapi.exe''');
    for I := 0 to Processes.Count - 1 do
    begin
      Process := Processes.ItemIndex(I);
      if not VarIsNull(Process.ExecutablePath) then
      begin
        Path := Process.ExecutablePath;
        ExeName := Process.Name;
        Pid := Process.ProcessId;
        if CompareText(Copy(Path, 1, Length(Prefix)), Prefix) = 0 then
        begin
          if CompareText(ExeName, 'Mulo.exe') = 0 then
            Result := True
          else if KillEngine then
            Exec(ExpandConstant('{sys}\taskkill.exe'), '/PID ' + IntToStr(Pid) + ' /T /F', '',
              SW_HIDE, ewWaitUntilTerminated, ResultCode);
        end;
      end;
    end;
  except
    // No WMI: nothing is proven running, and a file in use fails the copy
    // with Inno's own Retry/Abort.
    Log('Could not list the running processes: ' + GetExceptionMessage);
  end;
end;

// False when the person cancels with the app still open.
function EnsureAppClosed: Boolean;
begin
  Result := True;
  while ScanAppProcesses(False) do
  begin
    if SuppressibleMsgBox(CustomMessage('AppRunning'), mbError, MB_RETRYCANCEL, IDCANCEL) = IDCANCEL then
    begin
      Result := False;
      Exit;
    end;
  end;
  ScanAppProcesses(True);
end;

// A non-empty result stops Setup at «Preparing to Install», and a silent
// install with exit code 7. The folder first: a /DIR= pointing at the
// person's Documents must stop before anything there is emptied.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Dir: String;
begin
  Result := '';
  Dir := ExpandConstant('{app}');
  if not IsOwnDir(Dir) and DirHoldsFiles(Dir) then
    Result := FmtMessage(CustomMessage('DirNotEmpty'), [Dir])
  else if not EnsureAppClosed then
    Result := CustomMessage('AppStillRunning');
end;

function InitializeUninstall: Boolean;
begin
  Result := EnsureAppClosed;
end;
