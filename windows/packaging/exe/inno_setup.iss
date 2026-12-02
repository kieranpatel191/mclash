[Setup]
AppId={{APP_ID}}
AppVersion={{APP_VERSION}}
AppName={{DISPLAY_NAME}}
AppPublisher={{PUBLISHER_NAME}}
AppPublisherURL={{PUBLISHER_URL}}
AppSupportURL={{PUBLISHER_URL}}
AppUpdatesURL={{PUBLISHER_URL}}
DefaultDirName={{INSTALL_DIR_NAME}}
DisableProgramGroupPage=yes
OutputDir=.
OutputBaseFilename={{OUTPUT_BASE_FILENAME}}
Compression=lzma
SolidCompression=yes
SetupIconFile={{SETUP_ICON_FILE}}
UninstallDisplayIcon={app}\{{EXECUTABLE_NAME}}
WizardStyle=modern
PrivilegesRequired={{PRIVILEGES_REQUIRED}}
#if VER >= EncodeVer(6,3,0)
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#else
ArchitecturesAllowed=x64 arm64
ArchitecturesInstallIn64BitMode=x64 arm64
#endif
CloseApplications=yes

[Code]
const
  INTERNET_OPTION_SETTINGS_CHANGED = 39;
  INTERNET_OPTION_REFRESH = 37;

function InternetSetOptionW(hInternet: THandle; dwOption: DWORD; lpBuffer: Integer; dwBufferLength: DWORD): BOOL;
  external 'InternetSetOptionW@wininet.dll stdcall';

procedure ResetUserSystemProxy(ForceClearConnections: Boolean);
var
  ProxyVal: String;
begin
  RegWriteDWordValue(
    HKCU,
    'Software\Microsoft\Windows\CurrentVersion\Internet Settings',
    'ProxyEnable',
    0
  );
  ProxyVal := '';
  RegQueryStringValue(
    HKCU,
    'Software\Microsoft\Windows\CurrentVersion\Internet Settings',
    'ProxyServer',
    ProxyVal
  );
  if ForceClearConnections or (Pos('127.0.0.1:', ProxyVal) > 0) or (Pos('localhost:', Lowercase(ProxyVal)) > 0) then
  begin
    RegDeleteValue(
      HKCU,
      'Software\Microsoft\Windows\CurrentVersion\Internet Settings\Connections',
      'DefaultConnectionSettings'
    );
    RegDeleteValue(
      HKCU,
      'Software\Microsoft\Windows\CurrentVersion\Internet Settings\Connections',
      'SavedLegacySettings'
    );
  end;
  InternetSetOptionW(0, INTERNET_OPTION_SETTINGS_CHANGED, 0, 0);
  InternetSetOptionW(0, INTERNET_OPTION_REFRESH, 0, 0);
end;

procedure CleanProtocolIfOwnedByMclash(Scheme: String);
var
  CmdVal: String;
begin
  if RegQueryStringValue(
    HKCU,
    'Software\Classes\' + Scheme + '\shell\open\command',
    '',
    CmdVal
  ) then
  begin
    if Pos('mclash.exe', Lowercase(CmdVal)) > 0 then
    begin
      RegDeleteKeyIncludingSubkeys(HKCU, 'Software\Classes\' + Scheme);
    end;
  end;
end;

procedure StopAndCleanRuntime(DeleteService: Boolean);
var
  Processes: TArrayOfString;
  i: Integer;
  ResultCode: Integer;
begin
  ResetUserSystemProxy(DeleteService);
  // Request graceful close first so SystemAction.handleExit() flushes config & proxy state.
  Exec('taskkill', '/im Mclash.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(600);

  Exec('sc', 'stop MclashHelperService', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  if DeleteService then
  begin
    Exec('sc', 'delete MclashHelperService', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    Exec('schtasks', '/Delete /TN Mclash /F', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'Mclash');
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', 'Mclash');
    RegDeleteKeyIncludingSubkeys(HKCU, 'Software\Classes\mclash');
    CleanProtocolIfOwnedByMclash('clash');
    CleanProtocolIfOwnedByMclash('clashmeta');
    DeleteFile(ExpandConstant('{app}\helper.secret'));
    DelTree(ExpandConstant('{commonappdata}\com.follow.mclash'), True, True, True);
  end;

  Processes := ['Mclash.exe', 'FlClashCore.exe', 'MclashHelperService.exe'];
  for i := 0 to GetArrayLength(Processes)-1 do
  begin
    Exec('taskkill', '/f /im ' + Processes[i], '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;
  ResetUserSystemProxy(DeleteService);
end;

procedure RegisterAndStartHelperService();
var
  HelperPath: String;
  BinArg: String;
  ResultCode: Integer;
begin
  HelperPath := ExpandConstant('{app}\MclashHelperService.exe');
  if FileExists(HelperPath) then
  begin
    BinArg := 'binPath= "\"' + HelperPath + '\"" start= auto';
    if not Exec('sc', 'config MclashHelperService ' + BinArg, '', SW_HIDE, ewWaitUntilTerminated, ResultCode) or (ResultCode <> 0) then
    begin
      Exec('sc', 'create MclashHelperService ' + BinArg, '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    end;
    Exec('sc', 'start MclashHelperService', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
  begin
    StopAndCleanRuntime(False);
  end
  else if CurStep = ssPostInstall then
  begin
    RegisterAndStartHelperService();
  end;
end;

function InitializeUninstall(): Boolean;
begin
  // Keep actual teardown deferred to CurUninstallStepChanged(usUninstall) after user confirms removal.
  Result := True;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then
  begin
    StopAndCleanRuntime(True);
  end;
end;

[Languages]
{% for locale in LOCALES %}
{% if locale.lang == 'en' %}Name: "english"; MessagesFile: "compiler:Default.isl"{% endif %}
{% if locale.lang == 'zh' %}
Name: "chineseSimplified"; MessagesFile: {% if locale.file %}{{ locale.file }}{% else %}"compiler:Languages\\ChineseSimplified.isl"{% endif %}
{% endif %}
{% endfor %}

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: {% if CREATE_DESKTOP_ICON != true %}unchecked{% else %}checkedonce{% endif %}

[Files]
Source: "{{SOURCE_DIR}}\\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\\{{DISPLAY_NAME}}"; Filename: "{app}\\{{EXECUTABLE_NAME}}"
Name: "{autodesktop}\\{{DISPLAY_NAME}}"; Filename: "{app}\\{{EXECUTABLE_NAME}}"; Tasks: desktopicon

[Run]
Filename: "{app}\\{{EXECUTABLE_NAME}}"; Description: "{cm:LaunchProgram,{{DISPLAY_NAME}}}"; Flags: {% if PRIVILEGES_REQUIRED == 'admin' %}runascurrentuser{% endif %} nowait postinstall skipifsilent
