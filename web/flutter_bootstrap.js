{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href,
    canvasKitVariant: 'full',
    // WebKit can clear the GPU canvas on rotation until another tap.
    // iPadOS can request desktop sites with a Macintosh user agent.
    canvasKitForceCpuOnly: /iPad|iPhone|iPod/.test(navigator.userAgent) ||
      (navigator.userAgent.includes('Macintosh') && navigator.maxTouchPoints > 1),
    fontFallbackBaseUrl: new URL('fonts/', document.baseURI).href,
  },
});
