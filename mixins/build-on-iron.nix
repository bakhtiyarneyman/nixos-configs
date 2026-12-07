{...}: {
  config = {
    programs.ssh.hosts.iron-builder = {
      order = 50;
      ConnectTimeout = 5;
      HostKeyAlias = "iron-tailscale";
      HostName = "iron-tailscale";
    };

    nix = {
      buildMachines = [
        {
          hostName = "iron-builder";
          system = "x86_64-linux";
          protocol = "ssh-ng";
          sshUser = "nix-remote-builder";
          sshKey = "/etc/ssh/ssh_host_ed25519_key";
          maxJobs = 32;
          speedFactor = 10;
          supportedFeatures = [
            "nixos-test"
            "benchmark"
            "big-parallel"
            "kvm"
          ];
          mandatoryFeatures = [];
        }
      ];
      distributedBuilds = true;
    };
  };
}
