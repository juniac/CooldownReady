using System;
using System.Linq;
using System.Reflection;
using System.Threading.Tasks;
using Velopack;

namespace CooldownReady.Services
{
    /// <summary>
    /// Velopack 기반 자동 업데이트. 피드 URL은 csproj의 VelopackFeedUrl 속성에서 온다.
    /// Velopack으로 설치된 경우에만 동작하며, 개발 실행이나 다른 방식 설치에서는 아무 것도 하지 않는다.
    /// </summary>
    public sealed class UpdateService
    {
        private readonly UpdateManager? _manager;

        public UpdateService()
        {
            try
            {
                string? feedUrl = typeof(UpdateService).Assembly
                    .GetCustomAttributes<AssemblyMetadataAttribute>()
                    .FirstOrDefault(a => a.Key == "VelopackFeedUrl")?.Value;

                if (!string.IsNullOrWhiteSpace(feedUrl))
                {
                    _manager = new UpdateManager(feedUrl);
                }
            }
            catch (Exception ex)
            {
                ErrorLogger.Log("UpdateManager 초기화 오류", ex);
            }
        }

        /// <summary>Velopack으로 설치된 앱에서만 true.</summary>
        public bool CanUpdate => _manager?.IsInstalled == true;

        public string CurrentVersion =>
            _manager?.CurrentVersion?.ToString()
            ?? typeof(UpdateService).Assembly.GetName().Version?.ToString(3)
            ?? "";

        /// <summary>새 버전이 있으면 반환하고, 없거나 업데이트 불가면 null.</summary>
        public async Task<UpdateInfo?> CheckAsync()
        {
            if (!CanUpdate)
                return null;

            return await _manager!.CheckForUpdatesAsync();
        }

        public Task DownloadAsync(UpdateInfo update, Action<int>? progress = null)
        {
            return _manager!.DownloadUpdatesAsync(update, progress);
        }

        /// <summary>다운로드한 업데이트를 적용하고 앱을 다시 시작한다. 호출 즉시 프로세스가 종료된다.</summary>
        public void ApplyAndRestart(UpdateInfo update)
        {
            _manager!.ApplyUpdatesAndRestart(update);
        }
    }
}
