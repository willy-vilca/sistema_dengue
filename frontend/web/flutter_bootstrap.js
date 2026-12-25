{{flutter_js}}
{{flutter_build_config}}

// Use the engine assets shipped with the build instead of a third-party CDN.
// Avoid a service worker cache for the authenticated, continuously updated portal.
_flutter.loader.load({
  config: { canvasKitBaseUrl: 'canvaskit/' },
});
