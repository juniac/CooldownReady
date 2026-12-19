# Velopack + Vercel Blob 배포 가이드

CooldownReady에 적용한 빌드 · 배포 · 자동 업데이트 구성을 다른 Windows(.NET) 애플리케이션에 그대로 옮기기 위한 문서입니다.
아래에서 `<App>`은 애플리케이션 이름(= Velopack 패키지 ID), `<store-id>`는 Vercel Blob 스토어 ID입니다.

## 1. 전체 구조

```
개발 PC                              Vercel Blob (public store)            사용자 PC
────────────────────────             ───────────────────────────           ─────────────────────────
scripts/release.ps1                  release/windows/<app>/                %LOCALAPPDATA%\<App>\
  1. dotnet publish                    releases.win.json   ← 피드             current\   (앱 파일)
  2. vpk download http  ◀───────────   <App>-x.y.z-full.nupkg                packages\  (받은 패키지)
  3. vpk pack                          <App>-x.y.z-delta.nupkg               Update.exe
  4. vercel blob put    ───────────▶   <App>-win-Setup.zip                 %APPDATA%\<App>\
                                              ▲                              settings.json, error.log
                                              │ rewrite
                              https://oeoe.io/release/:path*  ◀──── 앱이 시작 시 / 메뉴에서 피드 확인
```

- **피드**(`releases.win.json`)가 "어떤 버전이 있는지"의 유일한 출처입니다. 앱은 이 파일을 읽고 nupkg를 내려받습니다.
- **`Setup.exe`** 는 `<App>-win-Setup.zip`으로 압축해 올립니다. 최초 설치에만 쓰이고, 업데이트는 nupkg(가능하면 delta)로 이루어집니다.
- 앱은 Blob 주소를 직접 알지 않고 `https://oeoe.io/release/...`만 압니다. 저장소를 옮겨도 rewrite만 바꾸면 배포된 앱은 그대로 동작합니다.

## 2. 현재 값 (CooldownReady)

| 항목 | 값 |
|---|---|
| Velopack / vpk 버전 | 1.2.161 (NuGet 패키지와 `vpk` 도구 버전을 반드시 맞춘다) |
| 패키지 ID | `CooldownReady` |
| 채널 | `win` (vpk 기본값) |
| 피드 URL (앱에 내장) | `https://oeoe.io/release/windows/cooldownready` |
| Blob 경로 | `release/windows/cooldownready/` |
| Blob 직접 주소 | `https://<store-id>.public.blob.vercel-storage.com/release/windows/cooldownready/...` |
| 설치 폴더 | `%LOCALAPPDATA%\CooldownReady` |
| 설정 · 로그 폴더 | `%APPDATA%\CooldownReady` |
| 설치 파일 | `https://oeoe.io/release/windows/cooldownready/CooldownReady-win-Setup.zip` (안에 `CooldownReady-win-Setup.exe`) |

> v1.1.1 ~ v1.1.3은 피드 URL `https://oeoe.io/release/windows`(폴더 구분 없음)를 내장하고 배포됐습니다.
> 이 설치본들이 새 위치를 쓰는 버전으로 넘어올 수 있도록 `release/windows/` 바로 아래의 파일은 지우지 않습니다(3장의 "피드 위치를 옮길 때" 참고).

## 3. 새 애플리케이션에 적용할 때 먼저 정할 것

1. **패키지 ID** — 파일 이름(`<ID>-1.0.0-full.nupkg`, `<ID>-win-Setup.exe`)과 설치 폴더(`%LOCALAPPDATA%\<ID>`)를 결정합니다. 배포 후에는 바꿀 수 없다고 생각해야 합니다.
2. **Blob 경로 / 피드 URL** — 배포된 앱에 내장되므로 첫 공개 전에 확정합니다.
3. **설정 저장 위치** — `%LOCALAPPDATA%\<ID>` 안에 두면 안 됩니다(4.4 참고).

### 앱마다 폴더를 나눈다

피드 파일 이름은 `releases.<채널>.json`으로 고정이라, **같은 폴더 · 같은 채널에 두 앱을 둘 수 없습니다.**
그래서 앱마다 `release/windows/<app>/` 폴더를 씁니다.

| 항목 | 값 |
|---|---|
| Blob 경로 (스크립트 `-BlobPrefix`) | `release/windows/<app>` |
| 피드 URL (csproj `VelopackFeedUrl`) | `https://oeoe.io/release/windows/<app>` |

### 피드 위치를 옮길 때

피드 URL은 배포된 앱에 내장되어 있어, 위치를 바꾸면 기존 설치본은 새 위치를 모릅니다. 다음 순서로 옮깁니다.

1. 기존 파일을 새 위치로 복사합니다(`vercel blob copy`). 다음 릴리스의 delta 기준이 됩니다.
2. csproj의 `VelopackFeedUrl`과 스크립트의 `-BlobPrefix`를 새 위치로 바꾸고 버전을 올려 릴리스합니다.
3. **같은 릴리스를 옛 위치에도 한 번 올립니다.**
   ```powershell
   .\scripts\release.ps1 -UploadOnly -BlobPrefix <옛 경로>
   ```
   옛 설치본은 옛 위치에서 이 버전을 받고, 이 버전부터는 새 위치를 확인합니다.
4. 옛 위치의 파일은 지우지 않습니다. 지우면 그 버전에 머물러 있는 설치본은 더 이상 업데이트를 받지 못합니다.

## 4. 애플리케이션 쪽 설정

### 4.1 csproj

```xml
<PropertyGroup>
  <Version>1.0.0</Version>
  <AssemblyVersion>1.0.0.0</AssemblyVersion>
  <FileVersion>1.0.0.0</FileVersion>

  <!-- 릴리스 스크립트와 앱이 함께 읽는 값 -->
  <VelopackPackId>MyApp</VelopackPackId>
  <VelopackFeedUrl>https://oeoe.io/release/windows/myapp</VelopackFeedUrl>
</PropertyGroup>

<ItemGroup>
  <PackageReference Include="Velopack" Version="1.2.161" />
  <!-- UpdateService가 런타임에 읽는다 -->
  <AssemblyMetadata Include="VelopackFeedUrl" Value="$(VelopackFeedUrl)" />
</ItemGroup>
```

WinUI 3(unpackaged) 앱은 추가로 다음이 필요합니다.

```xml
<WindowsPackageType>None</WindowsPackageType>
<!-- Windows App SDK 런타임을 앱에 포함: 사용자 PC에 런타임 설치가 필요 없다 -->
<WindowsAppSDKSelfContained>true</WindowsAppSDKSelfContained>
<!-- 자동 생성 Main을 끄고 Program.cs를 직접 작성한다 -->
<DefineConstants>$(DefineConstants);DISABLE_XAML_GENERATED_MAIN</DefineConstants>
```

### 4.2 진입점

`VelopackApp.Build().Run()`은 **`Main`의 첫 줄**이어야 합니다. 설치 · 업데이트 · 제거 훅으로 실행된 경우 여기서 처리하고 종료하기 때문입니다.
`vpk pack`이 이 호출을 검사해 `Verified VelopackApp.Run() in ...` 로그를 남깁니다.

WinUI 3 — [Program.cs](../Program.cs):

```csharp
[STAThread]
private static void Main(string[] args)
{
    VelopackApp.Build().Run();

    WinRT.ComWrappersSupport.InitializeComWrappers();
    Application.Start(p =>
    {
        var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
        SynchronizationContext.SetSynchronizationContext(context);
        new App();
    });
}
```

WPF / WinForms / 콘솔은 기존 `Main` 맨 앞에 `VelopackApp.Build().Run();` 한 줄만 추가하면 됩니다
(WPF는 `App.xaml`의 빌드 작업을 `Page`로 바꾸고 `Main`을 직접 작성해야 합니다).

### 4.3 업데이트 서비스와 UI

[Services/UpdateService.cs](../Services/UpdateService.cs)를 그대로 복사하고 네임스페이스만 바꾸면 됩니다. 핵심 API는 네 가지입니다.

```csharp
var manager = new UpdateManager(feedUrl);          // 피드 URL
if (!manager.IsInstalled) return;                  // 개발 실행 등 설치본이 아니면 아무 것도 하지 않음
var update = await manager.CheckForUpdatesAsync(); // 새 버전 없으면 null
await manager.DownloadUpdatesAsync(update, percent => { /* 진행률 0~100 */ });
manager.ApplyUpdatesAndRestart(update);            // 즉시 종료 후 새 버전으로 재시작
```

UI 흐름은 [MainWindow.xaml.cs](../MainWindow.xaml.cs)의 `CheckForUpdatesAsync(bool manual)`을 참고합니다.

- 시작 시 자동 확인: 새 버전이 없거나 확인에 실패하면 조용히 끝냅니다.
- 메뉴의 "업데이트 확인": 결과(최신 / 실패 / 설치본 아님)를 항상 알려 줍니다.
- 새 버전이 있으면 확인 대화상자 → 진행바 → 재시작.
- 버전 표시는 `manager.CurrentVersion`(설치본) 또는 어셈블리 버전(개발 실행)을 씁니다.

### 4.4 설정 · 로그 저장 위치

**`%LOCALAPPDATA%\<패키지 ID>`에는 아무 것도 저장하지 않습니다.** 이 폴더는 Velopack 설치 폴더이고,
실제로 `Setup.exe`가 설치하면서 기존 내용을 지우는 것을 확인했습니다. 제거 시에도 폴더째 삭제됩니다.

- 설정 · 로그는 `%APPDATA%\<App>`(Roaming) 등 다른 위치에 둡니다 — [Services/ErrorLogger.cs](../Services/ErrorLogger.cs).
- 기존 버전이 `%LOCALAPPDATA%\<App>`에 설정을 두고 있었다면, Velopack 설치본으로 넘어오는 순간 그 설정은 사라집니다.
  이를 피하려면 패키지 ID를 폴더 이름과 다르게 정해야 합니다.

## 5. 호스팅 (Vercel)

### 5.1 Blob 스토어

- oeoe.io Vercel 프로젝트에 연결된 **public** Blob 스토어를 사용합니다.
- 업로드는 `vercel blob put --access public --pathname <경로> --force`로 하며, `--force`가 없으면 같은 경로 덮어쓰기가 거부됩니다.
- 캐시: 버전이 붙은 nupkg는 불변이므로 1년(`31536000`), 매번 덮어쓰는 `Setup.exe`와 피드는 최소값 60초.

### 5.2 rewrite

oeoe.io 프로젝트의 `vercel.json`:

```json
{
  "rewrites": [
    {
      "source": "/release/:path*",
      "destination": "https://<store-id>.public.blob.vercel-storage.com/release/:path*"
    }
  ]
}
```

`:path` 뒤의 `*`가 반드시 있어야 합니다. 없으면 `/release/파일` 한 단계만 넘어가고
`/release/windows/...` 같은 하위 폴더는 사이트의 404 페이지가 나옵니다.

### 5.3 Blob 인증 (개발 PC, 최초 1회)

리포 루트에서 실행합니다.

```powershell
npx vercel login
npx vercel link        # 기존 oeoe.io 프로젝트를 선택 (새 프로젝트를 만들지 않는다)
npx vercel env pull    # .env.local 에 BLOB_READ_WRITE_TOKEN 이 내려온다
```

- `.vercel/`과 `.env*`는 반드시 `.gitignore`에 넣습니다.
- 스크립트는 `.env.local`의 `BLOB_READ_WRITE_TOKEN`을 읽어 `--rw-token`으로 **명시적으로** 넘깁니다.
  `.env.local`에는 `VERCEL_OIDC_TOKEN`도 함께 들어오는데 `BLOB_STORE_ID`가 없어, CLI의 자동 감지에 맡기면
  `VERCEL_OIDC_TOKEN and BLOB_STORE_ID must both be set` 오류가 납니다.
- 환경 변수 `BLOB_READ_WRITE_TOKEN`이 설정되어 있으면 그것을 우선 사용합니다.

## 6. 릴리스 스크립트

[scripts/release.ps1](../scripts/release.ps1)을 복사한 뒤 바꿀 곳은 다음뿐입니다.

| 위치 | 바꿀 내용 |
|---|---|
| `$csprojPath` | 프로젝트 파일 이름 |
| `-BlobPrefix` 기본값 | Blob 경로 (예: `release/windows/myapp`) |
| `dotnet publish` 인자 | 런타임(`-r win-x64`), 플랫폼(`-p:Platform=x64`) |
| `vpk pack`의 `--mainExe`, `--packTitle`, `--icon` | 실행 파일 이름, 표시 이름, 아이콘 |

패키지 ID · 버전 · 피드 URL은 csproj에서 읽으므로 스크립트에 적지 않습니다.

스크립트가 하는 일:

1. `dotnet publish -c Release -r win-x64 --self-contained true` → `bin\velopack\publish`
2. `vpk download http --url <피드>` → 직전 릴리스를 `Releases\`로 받아 delta 생성의 기준으로 사용
3. `vpk pack --runtime win-x64 ...` → `Releases\`에 `Setup.exe`, full/delta nupkg, `releases.win.json` 생성
4. `Setup.exe`를 `<App>-win-Setup.zip`으로 압축한 뒤, 새 버전의 nupkg → Setup zip → **피드 순으로** 업로드. 피드를 마지막에 올려야 패키지가 다 올라가기 전에 새 버전이 노출되지 않습니다.

`Portable.zip`, `RELEASES`(구 Squirrel 호환), `assets.win.json`(vpk 배포 명령용)은 `Releases\`에만 남기고 올리지 않습니다.

| 옵션 | 용도 |
|---|---|
| (없음) | 빌드 + 패키징 + 업로드 |
| `-SkipUpload` | 업로드 없이 로컬 패키징까지만 (검증용) |
| `-UploadOnly` | 이미 `Releases\`에 있는 결과물만 업로드 |
| `-SkipDownload` | 직전 릴리스를 받지 않음 (첫 릴리스, 피드가 아직 없을 때) |

사전 준비:

```powershell
dotnet tool install -g vpk --version 1.2.161
```

Node.js(`npx`)가 필요합니다. Vercel CLI는 `npx vercel@latest`로 실행하므로 따로 설치하지 않습니다.

## 7. 릴리스 절차

1. csproj의 `Version`, `AssemblyVersion`, `FileVersion`을 올립니다.
2. Debug 빌드로 동작을 확인합니다.
3. `.\scripts\release.ps1` (첫 릴리스는 `-SkipDownload`).
4. 피드를 확인합니다.
   ```powershell
   curl.exe -s https://oeoe.io/release/windows/cooldownready/releases.win.json
   ```
   업로드 직후 최대 1분은 이전 피드가 캐시되어 보일 수 있습니다.
5. 설치된 이전 버전을 다시 실행(또는 메뉴 → 업데이트 확인)해 업데이트가 적용되는지 확인합니다.
6. 커밋 → `v<버전>` 태그 → GitHub 릴리스(다운로드는 oeoe.io의 Setup zip 링크로 안내).

## 8. 겪은 문제와 원인

| 증상 | 원인 / 해결 |
|---|---|
| `vpk pack` 경고 `defaulting to x86` | `--runtime win-x64`를 지정한다 |
| `VERCEL_OIDC_TOKEN and BLOB_STORE_ID must both be set` | `--rw-token`을 명시적으로 넘긴다 (5.3) |
| oeoe.io 경유 URL만 404, Blob 직접 주소는 200 | rewrite가 `/release/:path` 한 단계만 처리 → `:path*`로 바꾼다 (5.2) |
| `A release in this channel with the same or greater version already exists` | 같은 버전 재패키징. `y`로 덮어쓰거나, 업로드만 필요하면 `-UploadOnly` |
| 배포 직후 앱이 새 버전을 못 찾음 | 피드 캐시(60초). 1분 뒤 다시 확인 |
| 설치 후 기존 설정이 사라짐 | 설정이 `%LOCALAPPDATA%\<패키지 ID>`에 있었음 (4.4) |
| WinUI `Application.Start(_ => { _ = new App(); })` 컴파일 오류 | 람다 매개변수 이름이 `_`이면 discard가 아니라 변수다. 매개변수 이름을 바꾼다 |
| 설치 파일 실행 시 SmartScreen 경고 | 코드 서명이 없음 (9장) |

## 9. 코드 서명과 SmartScreen

- 현재 서명하지 않습니다. 브라우저로 받은 `Setup.exe`는 SmartScreen 경고가 뜨고, **추가 정보 → 실행**으로 설치합니다.
- 로컬에서 빌드해 바로 실행한 파일은 "인터넷에서 받은 파일" 표시가 없어 경고가 뜨지 않습니다. 배포 전 확인만으로는 경고 유무를 알 수 없습니다.
- 서명하더라도 평판이 쌓이기 전까지는 경고가 나올 수 있습니다(EV 인증서도 즉시 통과하지 않음).
- 인증서를 마련하면 `vpk pack`에 `--signParams "<signtool 인자>"` 또는 `--azureTrustedSignFile <metadata.json>`을 추가합니다.
  앱 파일과 `Setup.exe`가 함께 서명됩니다.

## 10. 용량 참고

.NET 런타임과 Windows App SDK를 모두 포함하므로 `Setup.exe`와 full nupkg가 각각 약 100MB입니다.
업데이트는 delta 패키지로 받으며, 코드만 바뀐 릴리스는 수백 KB 수준입니다(1.1.2 → 1.1.3: 약 295KB).
