# PiliPlus4WOA: patch flutter_inappwebview_windows shutdown resource cleanup.
#
# Why this patch is needed:
# InAppWebViewManager stores WinRT / DirectComposition resources (compositor_,
# graphics_context_, dispatcher_queue_controller_, rohelper_) as inline static
# globals and never releases them in ~InAppWebViewManager(). On process exit,
# wWinMain() calls CoUninitialize() and returns, after which LdrShutdownProcess
# runs DllMain(DLL_PROCESS_DETACH) -> atexit static destructors under the OS
# loader lock. Releasing static ICompositor there triggers dcomp.dll /
# coremessaging.dll fail-fast (0xe0464645), and ~RoHelper() calls
# RoUninitialize() / FreeLibrary() under the loader lock.
#
# This patch:
#   1. Reference-counts live InAppWebViewManager instances and tears down the
#      static WinRT / DComp resources in reverse order inside
#      ~InAppWebViewManager() (while still on the UI STA thread before
#      CoUninitialize() and DLL_PROCESS_DETACH).
#   2. Destroys cookieManager / headlessInAppWebViewManager /
#      inAppBrowserManager before inAppWebViewManager in
#      ~FlutterInappwebviewWindowsPlugin() so all WebView visuals are released
#      before compositor_ and rohelper_.

$ErrorActionPreference = "Stop"

$RootOverride = if ($args.Count -ge 1) { [string]$args[0] } else { "" }

function Read-Text($path) {
    return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}

function Write-Text($path, $text) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($path, $text, $utf8NoBom)
}

function Get-Normalized($path) {
    $raw = Read-Text $path
    return @{ crlf = $raw.Contains("`r`n"); text = $raw.Replace("`r`n", "`n") }
}

function Save-Normalized($path, $state) {
    $out = $state.text
    if ($state.crlf) { $out = $out.Replace("`n", "`r`n") }
    Write-Text $path $out
}

$webviewDir = $null
if (-not [string]::IsNullOrEmpty($RootOverride)) {
    $webviewDir = $RootOverride
} else {
    $repoRoot = if ($env:GITHUB_WORKSPACE) { $env:GITHUB_WORKSPACE } else { (Get-Location).Path }
    $pkgConfig = Join-Path $repoRoot ".dart_tool/package_config.json"
    if (-not (Test-Path -LiteralPath $pkgConfig)) {
        throw ".dart_tool/package_config.json not found ($pkgConfig) -- run 'flutter pub get' first"
    }
    $json = Read-Text $pkgConfig | ConvertFrom-Json
    $entry = $json.packages | Where-Object { $_.name -eq "flutter_inappwebview_windows" } | Select-Object -First 1
    if ($null -eq $entry) {
        throw "flutter_inappwebview_windows not found in $pkgConfig"
    }
    $uri = [System.Uri]$entry.rootUri
    $webviewDir = $uri.LocalPath
}

$mgrHeaderPath = Join-Path $webviewDir "windows/in_app_webview/in_app_webview_manager.h"
$mgrCppPath = Join-Path $webviewDir "windows/in_app_webview/in_app_webview_manager.cpp"
$pluginCppPath = Join-Path $webviewDir "windows/flutter_inappwebview_windows_plugin.cpp"

foreach ($p in @($mgrHeaderPath, $mgrCppPath, $pluginCppPath)) {
    if (-not (Test-Path -LiteralPath $p)) {
        throw "flutter_inappwebview_windows source not found: $p"
    }
}

Write-Host "flutter_inappwebview_windows dir: $webviewDir"

$edits = @(
    @{
        file  = $mgrHeaderPath
        label = "in_app_webview_manager.h: add instance_count_ static refcount"
        old   = @'
    WNDCLASS windowClass_ = {};
    inline static bool valid_ = false;
  };
'@
        new   = @'
    WNDCLASS windowClass_ = {};
    inline static bool valid_ = false;
    inline static int instance_count_ = 0;
  };
'@
    },
    @{
        file  = $mgrCppPath
        label = "in_app_webview_manager.cpp: increment instance_count_ in ctor"
        old   = @'
  InAppWebViewManager::InAppWebViewManager(const FlutterInappwebviewWindowsPlugin* plugin)
    : plugin(plugin),
    ChannelDelegate(plugin->registrar->messenger(), InAppWebViewManager::METHOD_CHANNEL_NAME)
  {
    if (!rohelper_) {
'@
        new   = @'
  InAppWebViewManager::InAppWebViewManager(const FlutterInappwebviewWindowsPlugin* plugin)
    : plugin(plugin),
    ChannelDelegate(plugin->registrar->messenger(), InAppWebViewManager::METHOD_CHANNEL_NAME)
  {
    instance_count_++;
    if (!rohelper_) {
'@
    },
    @{
        file  = $mgrCppPath
        label = "in_app_webview_manager.cpp: release static WinRT/DComp resources before DLL_PROCESS_DETACH"
        old   = @'
  InAppWebViewManager::~InAppWebViewManager()
  {
    debugLog("dealloc InAppWebViewManager");
    webViews.clear();
    keepAliveWebViews.clear();
    windowWebViews.clear();
    UnregisterClass(windowClass_.lpszClassName, nullptr);
    plugin = nullptr;
  }
'@
        new   = @'
  InAppWebViewManager::~InAppWebViewManager()
  {
    debugLog("dealloc InAppWebViewManager");
    webViews.clear();
    keepAliveWebViews.clear();
    windowWebViews.clear();
    UnregisterClass(windowClass_.lpszClassName, nullptr);
    plugin = nullptr;
    // PiliPlus4WOA: release static WinRT/DComp resources on the UI STA thread
    // before CoUninitialize() and DLL_PROCESS_DETACH to prevent dcomp.dll
    // fail-fast (0xe0464645) on process exit.
    if (--instance_count_ <= 0) {
      instance_count_ = 0;
      compositor_ = nullptr;
      graphics_context_.reset();
      dispatcher_queue_controller_ = nullptr;
      valid_ = false;
      rohelper_.reset();
    }
  }
'@
    },
    @{
        file  = $pluginCppPath
        label = "flutter_inappwebview_windows_plugin.cpp: tear down managers before inAppWebViewManager"
        old   = @'
  FlutterInappwebviewWindowsPlugin::~FlutterInappwebviewWindowsPlugin()
  {
    webViewEnvironmentManager = nullptr;
    inAppWebViewManager = nullptr;
    inAppBrowserManager = nullptr;
    headlessInAppWebViewManager = nullptr;
    cookieManager = nullptr;
  }
'@
        new   = @'
  FlutterInappwebviewWindowsPlugin::~FlutterInappwebviewWindowsPlugin()
  {
    cookieManager = nullptr;
    headlessInAppWebViewManager = nullptr;
    inAppBrowserManager = nullptr;
    inAppWebViewManager = nullptr;
    webViewEnvironmentManager = nullptr;
  }
'@
    }
)

# Pass 1: verify every anchor before writing anything.
$states = @{}
foreach ($p in @($mgrHeaderPath, $mgrCppPath, $pluginCppPath)) {
    $states[$p] = Get-Normalized $p
}
foreach ($e in $edits) {
    $e.oldN = $e.old.Replace("`r`n", "`n")
    $e.newN = $e.new.Replace("`r`n", "`n")
    $text = $states[$e.file].text
    if ($text.Contains($e.newN)) { continue }
    if (-not $text.Contains($e.oldN)) {
        throw "anchor not found in $($e.file) for '$($e.label)'"
    }
}
Write-Host "all anchors verified in $webviewDir"

# Pass 2: apply.
foreach ($e in $edits) {
    $state = $states[$e.file]
    if ($state.text.Contains($e.newN)) {
        Write-Host "  already patched: $($e.label)"
        continue
    }
    $state.text = $state.text.Replace($e.oldN, $e.newN)
    Write-Host "  patched: $($e.label)"
}

foreach ($p in $states.Keys) {
    if ((Get-Normalized $p).text -cne $states[$p].text) {
        Save-Normalized $p $states[$p]
    }
}
Write-Host "flutter_inappwebview_windows patched OK: $webviewDir"
