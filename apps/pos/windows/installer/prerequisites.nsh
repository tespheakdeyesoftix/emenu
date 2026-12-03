!include "LogicLib.nsh"
!include "FileFunc.nsh"
!include "WordFunc.nsh"
!include "x64.nsh"

Var VCRequired
Var WebViewRequired
Var WebViewVersion
!ifndef CHECK_ONLY
Var PrerequisiteExitCode
!endif

!macro CheckCRTFile FileName
  ClearErrors
  ${GetFileVersion} "$WINDIR\System32\${FileName}" $0
  ${If} ${Errors}
    StrCpy $VCRequired 1
  ${Else}
    ${VersionCompare} "$0" "${VC_VERSION}" $1
    ${If} $1 == 2
      StrCpy $VCRequired 1
    ${EndIf}
  ${EndIf}
!macroend

Function CheckVCRuntime
  StrCpy $VCRequired 0
  ${DisableX64FSRedirection}
  !insertmacro CheckCRTFile "msvcp140.dll"
  !insertmacro CheckCRTFile "vcruntime140.dll"
  !insertmacro CheckCRTFile "vcruntime140_1.dll"
  ${EnableX64FSRedirection}
FunctionEnd

Function CheckWebViewRuntime
  ; Use machine-wide installation because setup may run under another admin.
  SetRegView 32
  ReadRegStr $WebViewVersion HKLM "SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}" "pv"
  SetRegView 64
  ReadRegStr $0 HKLM "SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}" "pv"
  ${VersionCompare} "$0" "$WebViewVersion" $1
  ${If} $1 == 1
    StrCpy $WebViewVersion $0
  ${EndIf}
  StrCpy $WebViewRequired 1
  ${If} $WebViewVersion != ""
    ; The standalone EXE reports the updater's version, not the browser version.
    ; Follow Microsoft's runtime presence check and also reject phantom keys.
    ${VersionCompare} "$WebViewVersion" "0.0.0.0" $1
    ${If} $1 == 1
      ${If} ${FileExists} "$PROGRAMFILES32\Microsoft\EdgeWebView\Application\$WebViewVersion\msedgewebview2.exe"
      ${OrIf} ${FileExists} "$PROGRAMFILES64\Microsoft\EdgeWebView\Application\$WebViewVersion\msedgewebview2.exe"
        StrCpy $WebViewRequired 0
      ${EndIf}
    ${EndIf}
  ${EndIf}
FunctionEnd

!ifndef CHECK_ONLY
Function InstallPrerequisites
  InitPluginsDir
  Call CheckVCRuntime
  ${If} $VCRequired == 1
    DetailPrint "Installing Microsoft Visual C++ x64 runtime..."
    SetOutPath "$PLUGINSDIR"
    ; Microsoft installers already contain compressed payloads.
    SetCompress off
    File "${PREREQ_DIR}\vc_redist.x64.exe"
    SetCompress auto
    ; Repair a matching registered installation if its actual DLLs are damaged.
    ReadRegStr $0 HKLM "SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64" "Version"
    ${If} $0 == ""
      SetRegView 32
      ReadRegStr $0 HKLM "SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64" "Version"
      SetRegView 64
    ${EndIf}
    StrCpy $1 $0 1
    ${If} $1 == "v"
      StrCpy $0 $0 "" 1
    ${EndIf}
    ${VersionCompare} "$0" "${VC_VERSION}" $1
    ${If} $0 != ""
    ${AndIf} $1 != 2
      ExecWait '"$PLUGINSDIR\vc_redist.x64.exe" /repair /quiet /norestart' $PrerequisiteExitCode
    ${Else}
      ExecWait '"$PLUGINSDIR\vc_redist.x64.exe" /install /quiet /norestart' $PrerequisiteExitCode
    ${EndIf}
    ${If} $PrerequisiteExitCode == 3010
    ${OrIf} $PrerequisiteExitCode == 1641
      SetRebootFlag true
    ${Else}
      Call CheckVCRuntime
      ${If} $VCRequired == 1
        MessageBox MB_OK|MB_ICONSTOP "Microsoft Visual C++ runtime installation did not complete (exit $PrerequisiteExitCode). Restart Windows if another installation is pending, then run setup again." /SD IDOK
        SetErrorLevel 10
        Abort
      ${EndIf}
    ${EndIf}
  ${EndIf}
  Call CheckWebViewRuntime
  ${If} $WebViewRequired == 1
    DetailPrint "Installing Microsoft Edge WebView2 x64 runtime..."
    SetOutPath "$PLUGINSDIR"
    SetCompress off
    File "${PREREQ_DIR}\MicrosoftEdgeWebView2RuntimeInstallerX64.exe"
    SetCompress auto
    ExecWait '"$PLUGINSDIR\MicrosoftEdgeWebView2RuntimeInstallerX64.exe" /silent /install' $PrerequisiteExitCode
    ${If} $PrerequisiteExitCode == 3010
    ${OrIf} $PrerequisiteExitCode == 1641
      SetRebootFlag true
    ${Else}
      Call CheckWebViewRuntime
      ${If} $WebViewRequired == 1
        MessageBox MB_OK|MB_ICONSTOP "Microsoft WebView2 runtime installation did not complete (exit $PrerequisiteExitCode). Restart Windows if another installation is pending, then run setup again." /SD IDOK
        SetErrorLevel 11
        Abort
      ${EndIf}
    ${EndIf}
  ${EndIf}
FunctionEnd
!endif
