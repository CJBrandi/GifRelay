(async () => {
    if (!["https://discord.com", "https://ptb.discord.com", "https://canary.discord.com"].includes(location.origin) ||
        !location.pathname.startsWith("/channels/")) return null;

    function favorites(settings) {
        const gifs = settings?.favoriteGifs?.gifs;
        if (!gifs || typeof gifs !== "object" || Array.isArray(gifs)) return null;
        const rows = Object.entries(gifs);
        if (!rows.length || rows.some(([url, gif]) => !url || !gif || typeof gif !== "object")) return null;
        // Equicord also stores non-GIF favorites with format zero.
        return rows.filter(([, gif]) => gif.format !== 0)
            .map(([url, gif]) => ({url, src: gif.src, order: gif.order}));
    }

    const common = globalThis.Vencord?.Webpack?.Common;
    if (common?.UserSettingsProtoStore) {
        try {
            await common.UserSettingsActionCreators?.FrecencyUserSettingsActionCreators?.loadIfNecessary?.();
            const rows = favorites(common.UserSettingsProtoStore.frecencyWithoutFetchingLatest);
            if (rows) return rows;
        } catch { /* Fall back to the Discord settings module. */ }
    }
    const chunks = globalThis.webpackChunkdiscord_app;
    if (!chunks) return null;
    let loader;
    chunks.push([[Symbol("GifRelay")], {}, require => { loader = require; }]);
    chunks.pop();
    if (!loader?.c) return null;
    for (const module of Object.values(loader.c)) {
        const exports = module?.exports;
        if (!exports || exports === globalThis) continue;
        let candidates;
        try { candidates = [exports, ...Object.values(exports)]; }
        catch { candidates = [exports]; }
        for (const candidate of candidates) {
            try {
                if (!candidate?.ProtoClass?.typeName?.endsWith(".FrecencyUserSettings") ||
                    typeof candidate.getCurrentValue !== "function") continue;
                if (typeof candidate.loadIfNecessary === "function") await candidate.loadIfNecessary();
                const rows = favorites(candidate.getCurrentValue());
                if (rows) return rows;
            } catch { /* Discord may still be loading its settings. */ }
        }
    }
    return null;
})()
