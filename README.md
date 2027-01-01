# Levada

*Levada 是馬德拉島（Madeira）上的引水道。*

在 iPad 上玩你自己的 Steam 遊戲。Levada 是 [Madeira](https://github.com/willfaust/madeira) 的改版：遊戲仍由 Madeira 的 Wine、FEX、DXMT 執行，Levada 加上 Big Picture 全螢幕介面、依晶片調整的效能模式，以及當機後自動退回的保護。

**目前狀態：尚未在真實 iPad 上執行過，也沒有任何效能實測數字。** 已驗證的只有：核心邏輯測試、改版能完整套用到指定版本的 Madeira，整個 App 的 Swift 程式碼對 iOS SDK 的型別檢查，以及介面在 iPad 模擬器上用假資料顯示正常（見 Actions 的 Check）。

![首頁、遊戲庫、效能頁與登入前的首頁](docs/preview.jpg)

*iPad 模擬器截圖。遊戲、帳號與封面都是假資料。*

## 功能

| 功能 | 來源 |
|---|---|
| Steam 登入（QR Code，或密碼加 Steam Guard）、已購遊戲清單、下載、雲端存檔 | Madeira。使用 Valve 自己的用戶端元件做授權檢查，不繞過 DRM |
| 執行 Windows 遊戲、觸控按鍵、手把、鍵盤滑鼠 | Madeira |
| Big Picture 首頁：主視覺、最近玩過、收藏、可安裝的遊戲，觸控與手把都能操作 | Levada |
| 觸控操作：移動搖桿、常用按鈕，每款遊戲各自選擇，可拖曳位置、縮放、增減 | 按鈕與編輯器來自 Madeira，首頁的「觸控」入口來自 Levada |
| 首頁的「免費遊戲」：8 款 Steam 免費遊戲，點一下加入帳號再安裝 | 領取功能與實測清單來自 Madeira，首頁這一排來自 Levada |
| 遊戲庫：已安裝／未安裝／收藏篩選、排序、搜尋（含中文與全形字） | Levada |
| Steam 官方 Big Picture（Valve 自己的介面，在 Windows 桌面裡執行） | Madeira，首頁最下方有按鈕 |
| 效能模式、引擎切換、當機保護 | Levada |
| 補幀（三種） | 功能來自 Madeira，Levada 加上首頁選單與自動設定 |
| DLSS 轉 MetalFX（實驗性，限 Direct3D 11） | 程式碼來自 DXMT，Madeira 沒有編入，Levada 把它編入並加上開關 |
| 48 GB 位址的 Unreal Engine 5 遊戲 | 備用的 8 GB 位址空間改為 Wine 與 Metal 各一半，避免遊戲以「顯示記憶體不足」結束。遊戲一拿到 48 GB 就分享，避免 Metal 先用完而讓顯示晶片當掉（這一步尚未在裝置上確認） |
| 繁體中文（整個 App 共 1500 多條） | 由 Madeira 的簡體中文轉換，再調整成台灣用語 |

### 效能模式

「開始」旁邊的按鈕可替每款遊戲選模式。以 11 吋 iPad（2388 × 1668）為例：

| 模式 | M2，8 GB | M3，8 GB | M4，8 GB | M4，16 GB |
|---|---|---|---|---|
| 流暢 | 1144×800，MetalFX 2×，60 FPS | 1144×800，MetalFX 2×，60 FPS | 1432×1000，MetalFX 1.5×，60 FPS | 1432×1000，MetalFX 1.5×，60 FPS |
| 平衡 | 1432×1000，MetalFX 1.5×，60 FPS | 1720×1200，60 FPS | 1720×1200，60 FPS | 1720×1200，60 FPS |
| 畫質 | 1720×1200，40 FPS | 1824×1272，60 FPS | 1824×1272，60 FPS | 2304×1608，60 FPS |
| 省電 | 1144×800，MetalFX 2×，30 FPS | 1144×800，MetalFX 2×，30 FPS | 1144×800，MetalFX 2×，30 FPS | 1144×800，MetalFX 2×，30 FPS |

這些是依晶片世代給的起始值，不是實測結果。M1 也能用，但 Levada 針對 M2 以上調校。

### 畫面增強

首頁的「畫面增強」可替每款遊戲選補幀方式，一次只能用一種。iPad 不支援的選項不會出現。

| 補幀 | 做法 | 代價 |
|---|---|---|
| MetalFX（2 倍） | Apple MetalFX 依前後兩張畫面算出中間畫面 | 會忽略 FPS 上限，介面文字與物體邊緣可能有殘影 |
| AI（30 → 60） | iOS 26 的影片補幀模型 | 只接受約 720p，所以會自動降低解析度並關閉 MetalFX 放大 |
| Lossless Scaling（2 倍） | 你在 Steam 購買的 Lossless Scaling | 要先在「設定 → 顯示與圖形」完成設定，選項才會出現 |

補幀讓畫面看起來更順，但操作延遲會增加，也更耗電。遊戲本身低於 30 FPS 時效果通常不好。

**DLSS 轉 MetalFX：** 開啟後，遊戲會以為有 NVIDIA 顯示卡，再到遊戲的畫面設定開 DLSS，實際由 MetalFX 放大。只支援 64 位元的 Direct3D 11 遊戲，不含 DLSS 補幀與光線重建。遊戲因此出問題時，關掉即可。

沒有光線追蹤：Madeira 的 Direct3D 12 沒有實作 DXR。

### 引擎

- **穩定**（預設）：把 Madeira 的雜務執行緒移到節能核心，讓效能核心留給遊戲。
- **加速（實驗性）**：再開啟 Madeira 內建、但作者預設關閉的四個加速開關。
- **Madeira 原版**：什麼都不加。

遊戲若在「加速」下自行停止，之後會自動改用「穩定」，可在效能頁再試一次。你在遊戲設定或 `madeira.cfg` 寫的值永遠優先。

## 安裝需求

- M2 以上的 iPad，iPadOS 26 以上，建議 8 GB 記憶體以上
- 用 SideStore、AltStore 或 Sideloadly 側載。無法上架 App Store
- 每次開 App 後要啟用 JIT（StikDebug 或內建方式），步驟見 Madeira 的 [JIT 說明](https://github.com/willfaust/madeira/blob/main/docs/JIT.md)

## 建置

**BariStore／SideStore／AltStore：** 加入這個來源，就能直接安裝與更新：

```
https://github.com/chenbread/frameforge/releases/latest/download/apps.json
```

維護者發佈新版：Build IPA 完成後，Actions → Release → Run workflow，填入該次執行的編號。

**GitHub Actions：** Actions → Build IPA → Run workflow。完成後在該次執行的 Artifacts 下載 `levada-ipa`。第一次需要數小時。

**自己的 Mac**（Xcode 26.6 以上、Homebrew）：

```sh
scripts/build-ipa.sh                     # 產生 dist/levada.ipa
scripts/build-ipa.sh --swift-optimized   # App 的 Swift 改用 -O 編譯
```

Madeira 官方只發行 Debug 組態，因為 Release 組態曾讓遊戲當機。Levada 預設只最佳化解壓縮用的 C 檔案；`--swift-optimized` 能讓介面與下載更快，但沒有在裝置上試過，所以要自己開啟。

## 限制

- 核心層級防作弊的遊戲（如 Valorant）無法執行。其他遊戲能不能跑，取決於 Madeira 的相容性。
- 用 Xcode 26 建置的版本在 iOS 27 上不支援外接電視輸出（那個 API 需要 Xcode 27）；其他功能不受影響。
- iPad 沒有風扇，長時間遊玩會降速。Madeira 偵測到過熱時會改鎖較低的影格率。
- 這不是 Valve 的產品，與 Valve 無關。

## 專案結構

```
upstream.env          使用的 Madeira 版本
overlay/Levada/   新增的 Swift 程式
scripts/apply.py      把改動套用到 Madeira（找不到對應位置就停止，不會只改一半）
localization/         字串
tests/                測試：run.sh、check-apply.py；preview/ 在模擬器顯示介面
```

與 Madeira 的其他差異：當機報告與執行紀錄預設**不會**上傳到 Madeira 團隊的伺服器（設定 → 日誌可開啟）。改版的問題請不要回報給 Madeira。

## 授權

GPL-3.0-or-later，附 Madeira Converter Exception（`COPYING`、`LICENSE-EXCEPTION.md`）。Madeira 的著作權屬於 Will Faust 與貢獻者；部分檔案來自 BCD，見 `LICENSE-BCD.md`。發布 IPA 時必須一併提供對應原始碼。
