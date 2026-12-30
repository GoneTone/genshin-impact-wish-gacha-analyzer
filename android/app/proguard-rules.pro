# Flutter Gradle 外掛會自動把這個檔案加進 release 的 R8 規則。

# 廣告 SDK（play-services-ads）帶進的 WorkManager 2.7.0 用 Room 2.2.5，它的保留規則只保留類別、
# 不保留建構子；R8 完整模式（AGP 9 預設）因此移除 WorkDatabase_Impl 的無參數建構子，
# Room 以反射建立資料庫時失敗，App 一啟動就閃退（鳴潮 1.9.0-rc.10）。
-keep class * extends androidx.room.RoomDatabase { <init>(); }

# 同一原因：WorkManager 自帶的規則也只保留 InputMerger 的類別，R8 移除了它的無參數建構子。
# 不會閃退，但執行一次性背景工作前以反射建立 OverwritingInputMerger 失敗，工作會直接標記為失敗（只留 log）。
-keep class * extends androidx.work.InputMerger { <init>(); }
