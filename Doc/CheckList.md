# PowerShell 相關
1. Shell\Windows\PowerShell 是存放支援 Powershell 5.1 的腳本的目錄，需檢查以下事項
    - 檔案編碼須為 UTF-8 BOM
    - 語法需支援 Powershell 5.1，避免使用新版本語法
2. 分析註解，需檢查以下事項
    - 須清楚描述腳本功能
    - 如有傳入參數，需包含參數說明
    - 須包含範例使用方式
    - 如有相依，需包含相依說明(模組、function)
3. 檢查 function 格式，需檢查以下事項
    - 需宣告[CmdletBinding()] 
    - 一般訊息用 Write-Output，進度、非必要、詳細訊息用 Write-Verbose，警告用 Write-Warning，錯誤用 Write-Error，不可使用 Write-Host(會破壞管線輸出)
    - 命名須遵守 Verb-Noun 規範
    - 如函式會修改系統狀態（如刪除檔案、寫入資料庫），建議加上 SupportsShouldProcess
    - 合理善用 PowerShell 內建的屬性標籤（Attributes）替代 if ($null -eq $Path) 來檢查參數
    - 開關參數用 [switch](ex. 用 [switch]$Force 取代 [bool]$Force，呼叫時只需寫 -Force 而不用寫 -Force $true)
    - 需正確使用結構區塊：begin、process、end
        - begin： 執行一次。適合用來初始化變數、建立資料庫連線、開啟檔案串流
        - process： 管線每傳入一筆物件就執行一次。核心邏輯放這裡（若非管線呼叫，也會執行一次）
        - end： 所有物件處理完後執行一次。適合用來關閉連線、釋放記憶體、輸出總結
    - 需正確處理錯誤、例外
    - 使用的資源須正確釋放（如關閉檔案串流、釋放資料庫連線）
    - 需回傳結構化物件（[PSCustomObject]）
4. 如果可以，安裝官方模組 PSScriptAnalyzer 來檢查腳本的語法與最佳實踐