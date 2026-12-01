{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.profiles.ctf;
  py = pkgs.python3Packages;
in
{
  options.profiles.ctf = {
    enable = lib.mkEnableOption "CTF toolkit (recon, web, crypto, reversing, forensics)";
    heavy.enable = lib.mkEnableOption "heavy CTF tools (Ghidra, Wireshark, QEMU, Burp, hashcat, angr)";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages =
      with pkgs;
      [
        # recon / network
        nmap
        masscan
        netexec
        tcpdump
        socat
        netcat-gnu
        dnsutils
        whois
        curl
        wget

        # web
        ffuf
        gobuster
        feroxbuster
        wfuzz
        nuclei
        sqlmap
        nikto

        # crypto / password
        john
        hydra
        seclists

        # reversing / binary
        gdb
        lldb
        radare2
        rizin
        cutter
        binutils
        strace
        ltrace
        patchelf
        checksec
        upx
        file
        xxd
        hexyl
        hexedit

        # python tooling
        python3
        py.pwntools
        py."z3-solver"
        py.pycryptodome
        py.scapy
        py.requests
        py.pillow
        py.ropper
        py.ropgadget
        py.capstone
        py.keystone-engine
        py.unicorn

        # forensics / stego
        exiftool
        binwalk
        foremost
        sleuthkit
        steghide
        stegseek
        zsteg
        pngcheck
        volatility3

        # mobile / java
        jadx
        apktool
        dex2jar
      ]
      ++ lib.optionals cfg.heavy.enable (
        with pkgs;
        [
          ghidra
          wireshark
          qemu
          burpsuite
          hashcat
          py.angr
        ]
      );
  };
}
