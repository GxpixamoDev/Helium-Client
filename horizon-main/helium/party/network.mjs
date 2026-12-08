const base = "https://network.client.playhelium.click";
function endpoint(value, webSocket) {
  const url = new URL(value);
  const local = ["localhost","127.0.0.1","[::1]"].includes(url.hostname);
  const secure = webSocket ? "wss:" : "https:";
  const clear = webSocket ? "ws:" : "http:";
  if ((url.protocol !== secure && !(local && url.protocol === clear)) || url.username || url.password || url.search || url.hash)
    throw Error("Network endpoints must use TLS or loopback.");
  if (webSocket && url.pathname === "/") url.pathname = "/friends";
  return webSocket ? url.href : url.href.replace(/\/$/,"");
}
export function network(saved = {}) {
  const origin = endpoint(process.env.HELIUM_NETWORK_ORIGIN || base, false);
  const directory = endpoint(process.env.HELIUM_DIRECTORY_URL || saved.directory || origin.replace(/^http/, "ws") + "/friends", true);
  const cosmetics = endpoint(process.env.HORIZON_COSMETICS_API || origin, false);
  return { directory, cosmetics };
}
