using System;
using System.Threading;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Velopack;

namespace CooldownReady
{
    /// <summary>
    /// 앱 진입점. Velopack이 설치/업데이트/제거 훅을 처리할 수 있도록
    /// XAML 자동 생성 Main(DISABLE_XAML_GENERATED_MAIN) 대신 직접 정의한다.
    /// </summary>
    public static class Program
    {
        [STAThread]
        private static void Main(string[] args)
        {
            // 반드시 가장 먼저 실행: 설치/업데이트 훅으로 실행된 경우 여기서 처리 후 종료된다.
            VelopackApp.Build().Run();

            WinRT.ComWrappersSupport.InitializeComWrappers();
            Application.Start(p =>
            {
                var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
                SynchronizationContext.SetSynchronizationContext(context);
                new App();
            });
        }
    }
}
