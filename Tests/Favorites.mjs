import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {runInNewContext} from "node:vm";

const swift = readFileSync(new URL("../MacApp/DiscordDesktop.swift", import.meta.url), "utf8");
const expression = swift.split('favoritesExpression = #"""')[1].split('"""#')[0];
const location = {origin: "https://discord.com", pathname: "/channels/@me"};
const store = {};
const Common = {UserSettingsProtoStore: store};
const read = () => runInNewContext(expression, {location, Vencord: {Webpack: {Common}}});
assert.equal(await read(), null);
store.frecencyWithoutFetchingLatest = {favoriteGifs: {gifs: {}}};
assert.equal(await read(), null);
const url = "https://example.invalid/cat.gif";
const gif = {src: url, order: 2, format: 1, extra: true};
Common.UserSettingsActionCreators = {FrecencyUserSettingsActionCreators: {
    async loadIfNecessary() {
        store.frecencyWithoutFetchingLatest.favoriteGifs.gifs = {
            [url]: gif, other: {format: 0}
        };
    }
}};
assert.deepEqual(JSON.parse(JSON.stringify(await read())), [{url, src: url, order: 2}]);
location.origin = "https://discord.com.example.invalid";
assert.equal(await read(), null);
location.origin = "https://discord.com";
location.pathname = "/login";
assert.equal(await read(), null);
console.log("Equicord reader checks passed");
