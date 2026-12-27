param(
    # WOA 修改版：本 fork 只有 Windows 一个平台，所有分支已收敛为 Windows 行为，
    # 因此该参数不再参与任何判断；保留它是为了不改动调用方
    # （.github/workflows/win_arm64.yml 仍以 `patch.ps1 windows` 调用）。
    [string]$platform = ""
)

$env:GIT_AUTHOR_NAME = "ci"
$env:GIT_AUTHOR_EMAIL = "example@example.com"
$env:GIT_COMMITTER_NAME = "ci"
$env:GIT_COMMITTER_EMAIL = "example@example.com"

# TODO: remove
# https://github.com/flutter/flutter/issues/182281
$NewOverScrollIndicator = "362b1de29974ffc1ed6faa826e1df870d7bec75f";

# https://github.com/bggRGjQaUbCoE/PiliPlus/issues/2106
# use `TouchGestureRecognizer` on all platforms
$TextSelectionPatch = "lib/scripts/text_selection.patch"

# https://github.com/bggRGjQaUbCoE/PiliPlus/issues/2107
$ImageAnimPatch = "lib/scripts/image_anim.patch"

# remove `_scheduleRebuild`
$LayoutBuilderPatch = "lib/scripts/layout_builder.patch"

# https://github.com/bggRGjQaUbCoE/PiliPlus/issues/2308
$NavigationDrawerPatch = "lib/scripts/navigation_drawer.patch"

# apply text color to icon color
$PopupMenuPatch = "lib/scripts/popup_menu.patch"

# remove `Hero` effect
$FABPatch = "lib/scripts/fab.patch"

# https://github.com/flutter/flutter/issues/139890
# https://github.com/flutter/flutter/issues/174689
# separator support
# clamp handle offset
# widgetspan selection support
# clear selection when tapping outside
# free selection if there is only one text
# clamp dragging selection behavior on Android
# show selection menu if secondary tap position is in text region on desktop
$SelectableRegionPatch = "lib/scripts/selectable_region.patch"

# https://github.com/flutter/flutter/issues/132047
# https://github.com/flutter/flutter/issues/174689
$EditableTextPatch = "lib/scripts/editable_text.patch"

# set `selectAllOnFocus` to `false` by default
$TextFieldPatch = "lib/scripts/text_field.patch"

# notify `userScrollDirection` only if position is actually changing
$ScrollPositionPatch = "lib/scripts/scroll_position.patch"

# expose `_shouldIgnorePointer`
$ScrollablePatch = "lib/scripts/scrollable.patch"

# expose
$ScaffoldPatch = "lib/scripts/scaffold.patch"

# fix nested scrollable gesture
# custom `HorizontalDragGestureRecognizer` support
$ScrollableGesturePatch = "lib/scripts/scrollable_gesture.patch"

# expose
$DraggableScrollableSheetPatch = "lib/scripts/draggable_scrollable_sheet.patch"

# expose
$TextPatch = "lib/scripts/text.patch"

# expose
$TextPainterPatch = "lib/scripts/text_painter.patch"

$SliverPatch = "lib/scripts/sliver.patch"

$HeroPatch = "lib/scripts/hero.patch"

$DoubleTapGesturePatch = "lib/scripts/double_tap_gesture.patch"

$MediaQueryPatch = "lib/scripts/media_query.patch"

# TODO: remove
# https://github.com/flutter/flutter/issues/124078
# https://github.com/flutter/flutter/pull/183261
$NullSafetySelectableRegionPatch = "lib/scripts/null_safety_for_selectable_region.patch"

# TODO: remove
# https://github.com/flutter/flutter/issues/90223
$ModalBarrierPatch = "lib/scripts/modal_barrier.patch"

# TODO: remove
# https://github.com/flutter/flutter/issues/182466
$MouseCursorPatch = "lib/scripts/mouse_cursor.patch"

Set-Location $env:FLUTTER_ROOT

$picks   = @()
$reverts = @()
$patches = @($ModalBarrierPatch, $TextSelectionPatch, $MouseCursorPatch,
            $ImageAnimPatch, $LayoutBuilderPatch, $NavigationDrawerPatch,
            $PopupMenuPatch, $FABPatch, $NullSafetySelectableRegionPatch,
            $SelectableRegionPatch, $EditableTextPatch, $TextFieldPatch,
            $ScrollPositionPatch, $ScrollablePatch, $ScrollableGesturePatch,
            $DraggableScrollableSheetPatch, $ScaffoldPatch, $TextPatch,
            $TextPainterPatch, $SliverPatch, $DoubleTapGesturePatch,
            $MediaQueryPatch, $HeroPatch,
            "lib/scripts/sliver_list.patch", "lib/scripts/sliver_persistent_header.patch")

foreach ($pick in $picks) {
    git stash
    git cherry-pick $pick --no-edit
    if ($LASTEXITCODE -eq 0) {
        git reset --soft HEAD~1
        Write-Host "$pick picked"
    } else {
        throw "$LASTEXITCODE"
    }
    git stash pop
}

foreach ($revert in $reverts) {
    git stash
    git revert $revert --no-edit
    if ($LASTEXITCODE -eq 0) {
        git reset --soft HEAD~1
        Write-Host "$revert reverted"
    } else {
        throw "$LASTEXITCODE"
    }
    git stash pop
}

foreach ($patch in $patches) {
    $patchPath = "$env:GITHUB_WORKSPACE/$patch"
    git apply --reverse --check $patchPath 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$patch already applied"
        continue
    }
    git apply --check $patchPath
    if ($LASTEXITCODE -ne 0) {
        throw "$LASTEXITCODE"
    }
    git apply $patchPath
    if ($LASTEXITCODE -ne 0) { throw "$LASTEXITCODE" }
}

Set-Location $env:GITHUB_WORKSPACE

$ModalBarrierPatchMaterial = "lib/scripts/material/modal_barrier_material.patch"

$NavigationDrawerPatchMaterial = "lib/scripts/material/navigation_drawer.patch"

$PopupMenuPatchMaterial = "lib/scripts/material/popup_menu.patch"

$FABPatchMaterial = "lib/scripts/material/fab.patch"

$TextFieldPatchMaterial = "lib/scripts/material/text_field.patch"

$ScaffoldPatchMaterial = "lib/scripts/material/scaffold.patch"

$HeroControllerPatchMaterial = "lib/scripts/material/hero_controller.patch"

$TabsPatchMaterial = "lib/scripts/material/tabs.patch"

# WOA 修改版：本 fork 只构建 Windows，所以上游按平台追加的
# bottom_sheet_android / bottom_sheet_ios_flutter_material 两个补丁不参与，
# 数组与上游 Windows 分支保持一致。
$patches_material = @($ModalBarrierPatchMaterial, $NavigationDrawerPatchMaterial, $PopupMenuPatchMaterial,
                    $FABPatchMaterial, $TextFieldPatchMaterial, $ScaffoldPatchMaterial,
                    $TabsPatchMaterial, $HeroControllerPatchMaterial,
                    "lib/scripts/material/app_bar.patch",
                    "lib/scripts/material/flexible_space_bar.patch")

# 解析当前 workspace 的依赖后，再通过 package_config 定位补丁目标。
Write-Host "running flutter pub get before patching dependencies..."
flutter pub get

function Get-PackageDirectory([string]$packageName) {
    $packageConfigPath = Join-Path $env:GITHUB_WORKSPACE ".dart_tool/package_config.json"
    $packageConfig = Get-Content -LiteralPath $packageConfigPath -Raw | ConvertFrom-Json
    $package = $packageConfig.packages | Where-Object { $_.name -eq $packageName } | Select-Object -First 1
    if (-not $package) {
        throw "$packageName missing from .dart_tool/package_config.json"
    }

    $rootUri = [System.Uri]$package.rootUri
    if ($rootUri.IsAbsoluteUri) {
        return $rootUri.LocalPath
    }
    return [System.IO.Path]::GetFullPath((Join-Path (Split-Path $packageConfigPath) $package.rootUri))
}

# Resolve material_ui from this workspace's package config instead of guessing
# from the newest package directory in the shared pub cache.
$MaterialUiDir = Get-PackageDirectory "material_ui"

if (-not (Test-Path -LiteralPath $MaterialUiDir)) {
    throw "material_ui package directory not found: $MaterialUiDir"
}

Write-Host "material_ui dir: $MaterialUiDir"

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
Get-ChildItem -Path "$env:GITHUB_WORKSPACE/lib/scripts/material" -Filter *.patch | ForEach-Object {
    $norm = [System.IO.File]::ReadAllText($_.FullName, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
    [System.IO.File]::WriteAllText($_.FullName, $norm, $utf8NoBom)
}

cd $MaterialUiDir

foreach ($patch in $patches_material) {
    $patchPath = "$env:GITHUB_WORKSPACE/$patch"
    git apply --reverse --check $patchPath 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$patch already applied"
        continue
    }
    git apply --check $patchPath
    if ($LASTEXITCODE -ne 0) {
        throw "$LASTEXITCODE"
    }
    git apply $patchPath
    if ($LASTEXITCODE -ne 0) { throw "$LASTEXITCODE" }
}

# SliverPersistentHeaderDelegate.build gains an optional childExtent parameter.
$cupertinoDir = Get-PackageDirectory "cupertino_ui"
$navPatch = Join-Path $env:GITHUB_WORKSPACE "lib/scripts/cupertino/nav_bar.patch"
$navPatchNorm = [System.IO.File]::ReadAllText($navPatch, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
[System.IO.File]::WriteAllText($navPatch, $navPatchNorm, $utf8NoBom)
Push-Location $cupertinoDir
try {
    git apply --reverse --check $navPatch 2>$null
    if ($LASTEXITCODE -ne 0) {
        git apply $navPatch
        if ($LASTEXITCODE -ne 0) { throw "cupertino nav_bar patch failed" }
    }
} finally { Pop-Location }

# WOA 修改版：对齐上游 Predidit/canvas_danmaku (#19 pipeline / #25 microsecond repaint)
# 与 bggRGjQaUbCoE/canvas_danmaku (#19 FilterQuality.low) 的弹幕渲染管线补丁。
$CanvasDanmakuDir = Get-PackageDirectory "canvas_danmaku"
if (-not (Test-Path -LiteralPath $CanvasDanmakuDir)) {
    throw "canvas_danmaku package directory not found: $CanvasDanmakuDir"
}
Write-Host "canvas_danmaku dir: $CanvasDanmakuDir"
$CanvasDanmakuPatch = Join-Path $env:GITHUB_WORKSPACE "lib/scripts/canvas_danmaku.patch"
$cdPatchNorm = [System.IO.File]::ReadAllText($CanvasDanmakuPatch, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
[System.IO.File]::WriteAllText($CanvasDanmakuPatch, $cdPatchNorm, $utf8NoBom)

Push-Location $CanvasDanmakuDir
try {
    git apply --reverse --check $CanvasDanmakuPatch 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "lib/scripts/canvas_danmaku.patch already applied"
    } else {
        git apply --check $CanvasDanmakuPatch
        if ($LASTEXITCODE -ne 0) {
            throw "canvas_danmaku.patch check failed with exit code $LASTEXITCODE"
        }
        git apply $CanvasDanmakuPatch
        if ($LASTEXITCODE -ne 0) {
            throw "canvas_danmaku.patch apply failed with exit code $LASTEXITCODE"
        }
        Write-Host "lib/scripts/canvas_danmaku.patch applied OK"
    }
} finally {
    Pop-Location
}

# WOA 修改版：给 media_kit_video 的 Windows 原生渲染路径打补丁
# （画面冻结的取证计数器 + SetSize 的锁修复）。
# 必须在 flutter pub get 之后 —— 那时 pub cache 里才有 media-kit 的 git 检出。
# 用锚点字符串替换而不是 git apply 的上下文补丁：那个目录名带 commit hash、
# 内容会随 pin 变化，上下文补丁对不上行号就会失败或错位；
# 而锚点找不到会直接 throw，让 CI 明确报错而不是悄悄漏打。
try {
    & "$env:GITHUB_WORKSPACE/lib/scripts/patch_media_kit_video.ps1"
    if ($LASTEXITCODE -ne 0) {
        throw "exit code $LASTEXITCODE"
    }
} catch {
    throw "patch_media_kit_video.ps1 failed: $_"
}

# WOA 修改版：回溯合入 nativeapi-core 上游针对 Windows 的两项修复
# （#97 移除全局 EVENT_OBJECT_LOCATIONCHANGE 鼠标/窗口移动洪泛 hook 并延迟安装遮挡监听；
#   #95 加固 WindowManager::GetCurrent / GetAll 跨线程与隐藏窗口查找）。
try {
    & "$env:GITHUB_WORKSPACE/lib/scripts/patch_cnativeapi.ps1"
    if ($LASTEXITCODE -ne 0) {
        throw "exit code $LASTEXITCODE"
    }
} catch {
    throw "patch_cnativeapi.ps1 failed: $_"
}

# WOA 修改版：修复 flutter_inappwebview_windows 进程退出时在 DLL_PROCESS_DETACH
# 阶段释放静态 DirectComposition / WinRT 对象触发 dcomp.dll 0xe0464645 闪退的问题。
try {
    & "$env:GITHUB_WORKSPACE/lib/scripts/patch_inappwebview_windows.ps1"
    if ($LASTEXITCODE -ne 0) {
        throw "exit code $LASTEXITCODE"
    }
} catch {
    throw "patch_inappwebview_windows.ps1 failed: $_"
}
