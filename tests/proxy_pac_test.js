// Run locally; keep the private PAC in the pipe, out of files and the Nix store:
// sops --decrypt --input-type binary --output-type binary secrets/proxy.pac \
//   | node tests/proxy_pac_test.js
// Failures deliberately omit PAC source, stack traces, and private hostnames.
const { readFileSync } = require("node:fs");
const vm = require("node:vm");

let currentCheck = "load PAC from stdin";

try {
  const context = vm.createContext({
    Date: undefined,
    dnsDomainIs: (host, domain) => host.endsWith(domain),
  });
  vm.runInContext(readFileSync(0, "utf8"), context, { timeout: 1000 });

  const hosts = [
    "ordinary.example.invalid",
    "youtube.com",
    "www.youtube.com",
    "m.youtube.com",
    "music.youtube.com",
    "WWW.YOUTUBE.COM.",
    "media.googlevideo.com",
    "i.ytimg.com",
  ];
  for (const host of hosts) {
    currentCheck = "route " + host;
    context.requestHost = host;
    context.requestUrl = `https://${host}/`;
    const route = vm.runInContext("FindProxyForURL(requestUrl, requestHost)", context, {
      timeout: 1000,
    });
    if (route !== "PROXY 127.0.0.1:1080") throw new Error("unexpected route");
  }

  console.log(`proxy.pac: ${hosts.length} routing checks passed`);
} catch {
  console.error(`proxy.pac: FAIL: ${currentCheck} (private details withheld)`);
  process.exitCode = 1;
}
