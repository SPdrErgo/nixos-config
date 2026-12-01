# Microsoft infrastructure and Windows-related tools, incl. SMB

{ pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    adidnsdump
    adreaper
    autobloody
    azurehound
    bloodhound-ce
    bloodhound-py
    chainsaw
    certi
    certipy
    certsync
    coercer
    donpapi
    enum4linux
    enum4linux-ng
    erosmb
    # evil-winrm
    evil-winrm-py
    go365
    gomapenum
    kerbrute
    knowsmore
    lil-pwny
    nbtscan
    nbtscanner
    offensive-azure
    powerview
    pre2k
    python3Packages.lsassy
    python3Packages.pypykatz
    rdwatool
    samba
    sccmhunter
    smbmap
    smbscan
    taskhound
    python3Packages.impacket
    ldapdomaindump
    responder
    smbclient-ng
    rusthound-ce
    ad-miner
  ];
}
