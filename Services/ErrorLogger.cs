using System;
using System.IO;

namespace CooldownReady.Services
{
    /// <summary>
    /// %APPDATA%\CooldownReady\error.log 에 오류를 기록합니다.
    /// </summary>
    public static class ErrorLogger
    {
        /// <summary>
        /// 설정·로그 폴더. %LOCALAPPDATA%\CooldownReady는 Velopack 설치 폴더(패키지 ID와 동일)라
        /// 업데이트/제거 시 지워질 수 있으므로 %APPDATA%(Roaming) 아래를 사용한다.
        /// </summary>
        public static string AppDataDirectory { get; } = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "CooldownReady");

        /// <summary>v1.1.0 이하가 설정을 저장하던 폴더 (마이그레이션 전용).</summary>
        public static string LegacyAppDataDirectory { get; } = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "CooldownReady");

        public static string LogPath => Path.Combine(AppDataDirectory, "error.log");

        public static void Log(string message)
        {
            System.Diagnostics.Debug.WriteLine(message);
            try
            {
                Directory.CreateDirectory(AppDataDirectory);
                File.AppendAllText(LogPath, $"[{DateTime.Now}] {message}\n\n");
            }
            catch
            {
                // 로그 기록 실패는 무시
            }
        }

        public static void Log(string context, Exception exception)
        {
            Log($"{context}: {exception}");
        }
    }
}
