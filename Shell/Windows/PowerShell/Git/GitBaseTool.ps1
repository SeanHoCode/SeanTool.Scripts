function Set-GitEncoding {
    <#
    .SYNOPSIS
        設定 Git 編碼相關選項

    .NOTES
        相依：Git CLI（git.exe），需可由 PATH 呼叫。
    #>
    git config --global i18n.commitencoding utf-8
    git config --global i18n.logoutputencoding utf-8
    set LESSCHARSET=utf-8
    git config --global core.quotepath false
}

function Test-GitRevision {
    <#
    .SYNOPSIS
        檢查指定的 Git 參照是否存在

    .NOTES
        相依：Git CLI（git.exe），需可由 PATH 呼叫。
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$RepoPath,
        [Parameter(Mandatory = $true)] [string[]]$Revision
    )

    foreach ($GitRevision in $Revision) {
        git -C $RepoPath rev-parse --verify --quiet --end-of-options "${GitRevision}^{commit}" | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Skipping repository '$RepoPath': Git revision '$GitRevision' was not found."
            return $false
        }
    }
    return $true
}

function Update-GitHubRelease {
    <#
    .SYNOPSIS
        將指定路徑下的檔案同步更新至 GitHub Release (支援新增與覆寫)

    .DESCRIPTION
        此函式封裝了 GitHub CLI (gh) 的 Release 指令
        會自動檢查指定的 Tag 是否已存在於 GitHub：
        - 若不存在：建立新的 Release 並上傳檔案
        - 若已存在：將檔案上傳至該 Release，若檔案名稱重複則直接覆寫 (Clobber)

    .PARAMETER FilePath
        必填。要上傳的檔案路徑。支援單一檔案路徑或萬用字元 (例如: "C:\dist\*.nupkg")

    .PARAMETER Repo
        必填。目標 GitHub 存儲庫，格式為 "擁有者/專案名" (例如: "seanhocode/MyTool")

    .PARAMETER Tag
        必填。Release 的標籤名稱 (例如: "v1.0.0")

    .PARAMETER Token
        必填。用於驗證身分的 GitHub 個人存取權杖 (PAT)

    .PARAMETER Title
        選填。建立新 Release 時使用的標題。若未提供，預設與 Tag 相同

    .EXAMPLE
        Update-GitHubRelease -FilePath ".\nupkgs\*.nupkg" -Repo "seanhocode/MyTool" -Tag "v1.0.5" -Token "ghp_xxx"

    .NOTES
        相依：GitHub CLI（gh.exe），需可由 PATH 呼叫。
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory=$true)] [string]$FilePath,

        [Parameter(Mandatory=$true)] [string]$Repo,

        [Parameter(Mandatory=$true)] [string]$Tag,

        [Parameter(Mandatory=$true)] [string]$Token,

        [Parameter(Mandatory=$false)] [string]$Title
    )

    process {
        Write-Host "========================================"
        Write-Host "Syncing Release Assets to: $Repo ($Tag)"

        # 1. 環境準備：檢查 gh cli 是否安裝並設定 Token
        if (-not (Get-Command "gh" -ErrorAction SilentlyContinue)) {
            Write-Error "GitHub CLI (gh) is not installed. Please install it first: winget install --id GitHub.cli --scope user (https://cli.github.com/)"
            return
        }
        $env:GH_TOKEN = $Token

        # 2. 檢查 Release 是否已存在
        # 2>$null 的作用是把可能出現的紅字錯誤訊息隱藏起來，保持畫面乾淨
        gh release view $Tag --repo $Repo 2>$null
        $releaseExists = ($LASTEXITCODE -eq 0)

        if ($releaseExists) {
            # 3a. 如果 Release 已存在，執行 upload 並開啟 --clobber (覆寫)
            Write-Host "Release '$Tag' exists. Uploading/Overwriting assets..."

            $ghArgs = @("release", "upload", "$Tag")
            $ghArgs += "$FilePath"
            $ghArgs += "--repo", "$Repo"
            $ghArgs += "--clobber"

            gh $ghArgs
        } else {
            # 3b. 如果 Release 不存在，執行 create
            Write-Host "Release '$Tag' not found. Creating new release..."
            
            $releaseTitle = if ([string]::IsNullOrWhiteSpace($Title)) { $Tag } else { $Title }
            
            $ghArgs = @("release", "create", "$Tag")
            $ghArgs += "$FilePath"
            $ghArgs += "--repo", "$Repo"
            $ghArgs += "--title", "$releaseTitle"
            $ghArgs += "--notes", "Auto-generated release for version $Tag"

            gh $ghArgs
        }

        # 4. 最後檢查執行狀態
        if ($LASTEXITCODE -eq 0) {
            Write-Host "Release synchronization succeeded."
        } else {
            Write-Error "Release synchronization failed. Exit code: $LASTEXITCODE"
        }
        Write-Host "========================================"
    }
}

function Remove-GitUntrackedFiles {
    <#
    .SYNOPSIS
        刪除指定 Git 存儲庫中未追蹤的檔案和目錄

    .DESCRIPTION
        此函式封裝了 Git 的 clean 指令，用於刪除未追蹤的檔案和目錄
        -d: 包含刪除未追蹤的目錄
        -f: 強制刪除 (force)
        -x: 包含被 .gitignore 忽略的檔案（例如 bin, obj, 暫存檔）
        --quiet: 減少輸出，增加速度

    .PARAMETER RepoPath
        必填。要清理的 Git 存儲庫資料夾路徑

    .EXAMPLE
        Remove-GitUntrackedFiles -RepoPath "C:\Projects\MyRepo"

    .NOTES
        相依：Git CLI（git.exe），需可由 PATH 呼叫。
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory=$true)] [string]$RepoPath
    )

    process {
        Push-Location $RepoPath

        # 2. 執行 Git 清理指令
        # -d: 包含刪除未追蹤的目錄
        # -f: 強制刪除 (force)
        # -x: 包含被 .gitignore 忽略的檔案（例如 bin, obj, 暫存檔）
        # --quiet: 減少輸出，增加速度
        git clean -fdx --quiet

        Pop-Location
    }
}

function Remove-GitGoneBranches {
    <#
    .SYNOPSIS
        刪除追蹤分支已不存在的本機分支

    .NOTES
        相依：Git CLI（git.exe），需可由 PATH 呼叫。
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)] [string]$RepoPath
    )

    git -C $RepoPath fetch --prune
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to prune remote references in '$RepoPath'."
    }

    $CurrentBranch = git -C $RepoPath symbolic-ref --quiet --short HEAD
    $Branches = git -C $RepoPath for-each-ref '--format=%(refname:short)%09%(upstream:track)' refs/heads
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to list branches in '$RepoPath'."
    }

    foreach ($Branch in $Branches) {
        $BranchName, $TrackingStatus = $Branch -split "`t", 2
        if ($TrackingStatus -ne "[gone]" -or $BranchName -eq $CurrentBranch) {
            continue
        }

        git -C $RepoPath branch -d -- $BranchName
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Could not delete branch '$BranchName' in '$RepoPath'. It may contain unmerged commits."
        }
    }
}

function Invoke-RepositoryClone {
    <#
    .SYNOPSIS
        克隆指定的 Git 存儲庫

    .DESCRIPTION
        此函式封裝了 Git 的 clone 指令，用於克隆指定的 Git 存儲庫

    .PARAMETER RepoUrl
        必填。要克隆的 Git 存儲庫 URL

    .PARAMETER TargetRootPath
        選填。克隆目標資料夾路徑，若未提供，則使用當前資料夾

    .EXAMPLE
        Invoke-RepositoryClone -RepoUrl "https://github.com.tw/seanhocode/Repo1.git" -TargetRootPath "C:\Projects"

    .NOTES
        相依：Git CLI（git.exe），需可由 PATH 呼叫。
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)] [string]$RepoUrl,
        [Parameter(Mandatory = $false)] [string]$TargetRootPath
    )

    process {
        $pushed = $false
        if (![string]::IsNullOrEmpty($TargetRootPath)) {
            Push-Location $TargetRootPath
            $pushed = $true
        }
        try {
            Write-Host "============================================="
            $repoName = [System.IO.Path]::GetFileNameWithoutExtension($RepoUrl)
        
            if (Test-Path $repoName) {
                Write-Host "Skip [$repoName]: Folder exists."
            } else {
                Write-Host "Downloading [$repoName]..."
                git clone $RepoUrl
            }
            Write-Host "============================================="
        }
        finally { if ($pushed) { Pop-Location } }
    }
}

function Switch-GitBranch {
    <#
    .SYNOPSIS
        切換指定 Git 存儲庫的分支

    .DESCRIPTION
        此函式封裝了 Git 的 checkout 指令，用於切換指定的分支
        並自動處理未提交的變更 (stash)

    .PARAMETER RepoPath
        必填。要切換分支的 Git 存儲庫資料夾路徑

    .PARAMETER TargetBranch
        必填。目標分支名稱

    .EXAMPLE
        Switch-GitBranch -RepoPath "C:\Projects\MyRepo" -TargetBranch "develop"

    .NOTES
        相依：Git CLI（git.exe），需可由 PATH 呼叫。
    #>
    [CmdletBinding()]
    param (
        # 接收來自管道的路徑
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)] [string]$RepoPath,

        [Parameter(Mandatory = $true)] [string]$TargetBranch
    )

    process {
        # 取得資料夾名稱，方便顯示日誌
        $repoName = [System.IO.Path]::GetFileName($RepoPath)

        # 檢查 .git 資料夾是否存在
        if (-not (Test-Path "$RepoPath\.git")) {
            Write-Host "Skip [$repoName]: Doesn't have .git folder."
            return # 注意：在 process 區塊中要用 return 來跳過當前物件，不能用 continue
        }

        Write-Host "Processing [$repoName] -> Target: $TargetBranch"

        # 切換進資料夾
        Push-Location $RepoPath

        try {
            # 取得目前分支
            # 2>&1 用來攔截可能的錯誤訊息到變數中
            $CurrentBranch = (git rev-parse --abbrev-ref HEAD 2>&1).Trim()
            Write-Host "    Current branch: $CurrentBranch"

            $Stashed = $false
            $HasChanges = git status --porcelain
            if ($HasChanges) {
                Write-Host "    Detected changes. Executing git stash..."
                git stash save "Auto-stash before switching to $TargetBranch" --quiet
                $Stashed = $true
            }

            # 如果不在目標分支，則切換
            if ($CurrentBranch -ne $TargetBranch) {
                Write-Host "    Switching to $TargetBranch..."
                # --quiet:隱藏切換的細節輸出
                git checkout $TargetBranch --quiet 2>&1 | Out-Null
            }

            # 更新分支
            Write-Host "    Fetching & Pulling latest..."
            git fetch origin --quiet
            git pull origin $TargetBranch --quiet

            Write-Host "    Updated to latest state."

            # 恢復 Stash
            if ($Stashed) {
                Write-Host "    Restoring stashed changes..."
                $PopResult = git stash pop --quiet 2>&1
                if ($LASTEXITCODE -ne 0) {
                    Write-Host "    Stash pop conflict. Please check manually."
                } else {
                    Write-Host "    Stash applied successfully."
                }
            }
        }
        catch {
            Write-Host "    An error occurred: $_"
        }
        finally {
            Pop-Location
        }
    }
}

function Invoke-BatchClone {
    <#
    .SYNOPSIS
        批次克隆多個 Git 存儲庫

    .DESCRIPTION
        此函式依序克隆多個 Git 存儲庫

    .PARAMETER RepoUrlList
        必填。要克隆的 Git 存儲庫 URL 列表

    .PARAMETER TargetFolderPath
        必填。克隆目標資料夾路徑

    .EXAMPLE
        $RepoUrlList = @(
            "https://github.com.tw/seanhocode/Repo1.git",
            "https://github.com.tw/seanhocode/Repo2.git",
            "https://github.com.tw/seanhocode/Repo3.git",
            "https://github.com.tw/seanhocode/Repo4.git",
            "https://github.com.tw/seanhocode/Repo5.git",
            "https://github.com.tw/seanhocode/Repo6.git"
        )

        Invoke-BatchClone -RepoUrlList $RepoUrlList -TargetFolderPath "C:\GSS\Radar\Project\Test"

    .NOTES
        相依：同檔案函式 Invoke-RepositoryClone；並需 Git CLI（git.exe）位於 PATH。
    #>
    param (
        [Parameter(Mandatory = $true)] [string[]]$RepoUrlList,
        [Parameter(Mandatory = $true)] [string]$TargetFolderPath
    )

    if (!(Test-Path $TargetFolderPath)) {
        New-Item -ItemType Directory -Force -Path $TargetFolderPath | Out-Null
        Write-Host "Create target folder: $TargetFolderPath" -ForegroundColor Cyan
    }

    Write-Host "Starting clone process..." -ForegroundColor Yellow
    foreach ($RepoUrl in $RepoUrlList) {
        Invoke-RepositoryClone -RepoUrl $RepoUrl -TargetRootPath $TargetFolderPath
    }

    Write-Host "All downloads done." -ForegroundColor Cyan
}

function Invoke-BatchSwitchBranch {
    <#
    .SYNOPSIS
        批次切換多個 Git 存儲庫的分支

    .DESCRIPTION
        此函式依序切換多個 Git 存儲庫的分支

    .PARAMETER RepoPaths
        必填。要切換分支的 Git 存儲庫資料夾路徑列表

    .PARAMETER TargetBranch
        必填。目標分支名稱

    .EXAMPLE
        $RepoPaths = @(
            "C:\Project\Repo1",
            "C:\Project\Repo2",
            "C:\Project\Repo3",
            "C:\Project\Repo4",
            "C:\Project\Repo5",
            "C:\Project\Repo6"
        )

        $TargetBranch = "master"

        Invoke-BatchSwitchBranch -RepoPaths $RepoPaths -TargetBranch $TargetBranch

    .NOTES
        相依：同檔案函式 Switch-GitBranch；並需 Git CLI（git.exe）位於 PATH。
    #>
    param (
        [Parameter(Mandatory = $true)] [string[]]$RepoPaths,
        [Parameter(Mandatory = $true)] [string]$TargetBranch
    )

    Write-Host ">>> Starting batch branch switch to [$TargetBranch]..." -ForegroundColor Yellow
    Write-Host "==================================================" -ForegroundColor Cyan

    # 使用管道將陣列一個個丟給核心邏輯
    $RepoPaths | Switch-GitBranch -TargetBranch $TargetBranch

    Write-Host "==================================================" -ForegroundColor Cyan
    Write-Host "--- All tasks completed. ---" -ForegroundColor Green
}

function Lock-GitCud {
    <#
    .SYNOPSIS
        鎖定指定 Git 存儲庫的所有寫入與異動操作（CUD），僅允許唯讀查詢

    .DESCRIPTION
        此函式透過雙重機制保護指定 Git 存儲庫不被 AI 或自動化腳本意外修改：
        1. 在 .git\hooks 建立所有支援的 Git 原生變更攔截腳本（commit、push、merge、rebase、checkout 等）
        2. 透過 Windows ACL (icacls) 將 .git 內部資料夾設為唯讀，徹底阻擋 add、reset、stash、tag 等寫入操作
        設定後仍可正常執行 git status、git log、git diff、git show 等唯讀查詢。

    .PARAMETER RepoPath
        選填。要鎖定的 Git 存儲庫資料夾路徑。若未提供，預設使用目前所在資料夾（.）

    .EXAMPLE
        Lock-GitCud

    .EXAMPLE
        Lock-GitCud -RepoPath "C:\Code\seanhocode\SeanTool.WPF"

    .NOTES
        相依：Windows 內建 icacls.exe；建議在非系統管理員之一般使用者權限下執行。
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false, ValueFromPipeline = $true)]
        [string]$RepoPath = "."
    )

    process {
        $resolvedPath = (Resolve-Path -Path $RepoPath -ErrorAction SilentlyContinue).Path
        if ([string]::IsNullOrEmpty($resolvedPath) -or -not (Test-Path "$resolvedPath\.git")) {
            Write-Warning "Skip [$RepoPath]: Doesn't have .git folder."
            return
        }

        $repoName = [System.IO.Path]::GetFileName($resolvedPath)
        Write-Host "============================================="
        Write-Host "Locking Git CUD operations for [$repoName]..."

        Push-Location $resolvedPath
        try {
            # 1. 建立所有支援的 Git 原生 CUD 攔截 Hooks
            $hookScript = @"
#!/bin/sh
echo "Blocked by safety hook: Git CUD operations are disabled."
exit 1
"@
            $hooks = @(
                "pre-commit",
                "prepare-commit-msg",
                "commit-msg",
                "pre-push",
                "pre-merge-commit",
                "pre-rebase",
                "post-checkout",
                "pre-applypatch",
                "applypatch-msg",
                "reference-transaction"
            )

            $hooksDir = ".git\hooks"
            if (-not (Test-Path $hooksDir)) {
                New-Item -ItemType Directory -Force -Path $hooksDir | Out-Null
            }

            foreach ($h in $hooks) {
                $hookScript | Set-Content -Path "$hooksDir\$h" -Encoding ASCII
            }

            # 2. 透過 Windows ACL 拒絕寫入與刪除 .git 內部資料庫（封殺 add / reset / stash / tag）
            icacls ".git" /deny "$($env:USERNAME):(OI)(CI)(W,D,DC)" /T /Q | Out-Null

            if ($LASTEXITCODE -eq 0) {
                Write-Host "Locked [$repoName]: All Git CUD operations are now blocked (Read-only mode)." -ForegroundColor Yellow
            } else {
                Write-Error "Failed to apply ACL lock on '$resolvedPath\.git'. Exit code: $LASTEXITCODE"
            }
        }
        catch {
            Write-Host "    An error occurred: $_" -ForegroundColor Red
        }
        finally {
            Pop-Location
        }
        Write-Host "============================================="
    }
}

function Unlock-GitCud {
    <#
    .SYNOPSIS
        解除指定 Git 存儲庫的 CUD 鎖定，恢復完整的 Git 讀寫與提交權限

    .DESCRIPTION
        此函式用於解除由 Lock-GitCud 套用的限制：
        1. 移除 .git 內部資料夾的 Windows ACL 唯讀拒絕規則
        2. 清除由 Lock-GitCud 建立的攔截用 Git Hooks 腳本（僅刪除包含本工具特徵字串的 Hook，不誤刪自訂 Hook）

    .PARAMETER RepoPath
        選填。要解鎖的 Git 存儲庫資料夾路徑。若未提供，預設使用目前所在資料夾（.）

    .EXAMPLE
        Unlock-GitCud

    .EXAMPLE
        Unlock-GitCud -RepoPath "C:\Code\seanhocode\SeanTool.WPF"

    .NOTES
        相依：Windows 內建 icacls.exe。
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false, ValueFromPipeline = $true)]
        [string]$RepoPath = "."
    )

    process {
        $resolvedPath = (Resolve-Path -Path $RepoPath -ErrorAction SilentlyContinue).Path
        if ([string]::IsNullOrEmpty($resolvedPath) -or -not (Test-Path "$resolvedPath\.git")) {
            Write-Warning "Skip [$RepoPath]: Doesn't have .git folder."
            return
        }

        $repoName = [System.IO.Path]::GetFileName($resolvedPath)
        Write-Host "============================================="
        Write-Host "Unlocking Git CUD operations for [$repoName]..."

        Push-Location $resolvedPath
        try {
            # 1. 移除 Windows ACL 拒絕寫入規則（必須先解鎖 ACL 才能刪除 .git\hooks 內的檔案）
            icacls ".git" /remove:d "$($env:USERNAME)" /T /Q | Out-Null

            # 2. 僅移除由 Lock-GitCud 建立的攔截 Hooks，保留專案原本自訂的 Hooks
            $hooks = @(
                "pre-commit",
                "prepare-commit-msg",
                "commit-msg",
                "pre-push",
                "pre-merge-commit",
                "pre-rebase",
                "post-checkout",
                "pre-applypatch",
                "applypatch-msg",
                "reference-transaction"
            )

            foreach ($h in $hooks) {
                $hookPath = ".git\hooks\$h"
                if (Test-Path $hookPath) {
                    $content = Get-Content -Path $hookPath -Raw -ErrorAction SilentlyContinue
                    if ($content -match "Blocked by safety hook: Git CUD operations are disabled\.") {
                        Remove-Item -Path $hookPath -Force
                    }
                }
            }

            Write-Host "Unlocked [$repoName]: Full Git read/write access restored." -ForegroundColor Green
        }
        catch {
            Write-Host "    An error occurred: $_" -ForegroundColor Red
        }
        finally {
            Pop-Location
        }
        Write-Host "============================================="
    }
}