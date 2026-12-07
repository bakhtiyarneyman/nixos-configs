{pkgs, ...}: {
  config = {
    environment.systemPackages = with pkgs; [
      edac-utils
    ];
    hardware.rasdaemon.enable = true;
  };
}
