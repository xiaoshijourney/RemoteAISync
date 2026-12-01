{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    canvasKitBaseUrl: 'canvaskit/',
  },
  onEntrypointLoaded: async (engineInitializer) => {
    const loader = document.getElementById('ras-loader');
    const status = document.getElementById('ras-loader-status');
    const retry = document.getElementById('ras-loader-retry');

    loader.classList.add('is-initializing');
    status.textContent = '正在初始化客户端…';

    try {
      const appRunner = await engineInitializer.initializeEngine();
      await appRunner.runApp();
    } catch (error) {
      console.error('RemoteAISync failed to start:', error);
      status.textContent = '客户端加载失败，请检查网络后重试。';
      retry.hidden = false;
      loader.classList.remove('is-initializing');
    }
  },
}).catch((error) => {
  console.error('RemoteAISync failed to load:', error);
  document.getElementById('ras-loader-status').textContent =
    '客户端资源加载失败，请检查网络后重试。';
  document.getElementById('ras-loader-retry').hidden = false;
});
