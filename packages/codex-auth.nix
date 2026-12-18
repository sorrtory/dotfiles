{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  versionCheckHook,
}:

stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "codex-auth";
  version = "0.4.1";

  src = fetchurl {
    url = "https://github.com/Loongphy/codex-auth/releases/download/v${finalAttrs.version}/codex-auth-linux-x64.tar.gz";
    hash = "sha256-z+BfDV+iFZoeiDwt4RxdcoDYPMTn62efnH7x4vJUDB4=";
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  sourceRoot = ".";

  installPhase = ''
    install -Dm755 codex-auth "$out/bin/codex-auth"
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  meta = {
    homepage = "https://github.com/Loongphy/codex-auth";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "codex-auth";
  };
})
