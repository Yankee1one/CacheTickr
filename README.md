# CacheTickr

Windows sistem tepsisinde çalışan bir bellek aracıdır. Açılışta ve her 30 saniyede bir sistem dosya önbelleğini, çalışma kümelerini ve standby listesini temizlemeyi dener. Tepsi menüsündeki **Belleği temizle** aynı işlemi elle başlatır. **Duraklat** otomatik temizliği durdurur.

Sistem geneli temizlik yönetici izni ister. Açık uygulamalar çalışmaya devam eder. Bellek yeniden kullanıldıkça RAM kullanımı artabilir ve önbelleğin yeniden dolması kısa süreli performans düşüşüne yol açabilir.

## Windows kurulumu

[CacheTickr kurulum dosyasını indir](https://github.com/Yankee1one/CacheTickr/releases/latest/download/CacheTickr-Setup.msi). İndirdiğin dosyaya çift tıkla. Son ekranda **Launch CacheTickr** kutusunu işaretleyip **Finish**'e basarsan uygulama açılır. Uygulamayı daha sonra Başlat menüsünden de açabilirsin. Uygulama sistem geneli bellek temizliği için yönetici izni ister.

## Kaynak koddan derleme

Windows PowerShell'de bu klasörden çalıştır:

```powershell
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /codepage:65001 /target:winexe /optimize+ /out:CacheTickr.exe /reference:System.Windows.Forms.dll /reference:System.Drawing.dll CacheTickr.cs
```

Oluşan **CacheTickr.exe** dosyasını aç. Son temizlik sonucunu görmek için saatin yanındaki simgeye sağ tıkla.
