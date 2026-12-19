{
  description = "learn-fpga: FPGA / RISC-V (FemtoRV) development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Older yosys (0.47) / iverilog (12.0): newer releases reject constructs
    # used throughout this repo (defparam in generate blocks, declare-after-use).
    nixpkgs-legacy.url = "github:NixOS/nixpkgs/nixos-24.11";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-legacy,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # The exact toolchain FemtoRV/FIRMWARE/makefile.inc expects on Linux x86_64.
      # It ships the rv32i/ilp32 (and other) multilibs the firmware links against,
      # which nixpkgs' cross toolchains don't provide.
      toolchainName = "riscv64-unknown-elf-gcc-8.3.0-2020.04.0-x86_64-linux-ubuntu14";
    in
    {
      packages = forAllSystems (
        pkgs:
        nixpkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
          sifive-riscv-toolchain = pkgs.stdenv.mkDerivation {
            pname = "sifive-riscv64-unknown-elf-gcc";
            version = "8.3.0-2020.04.0";
            src = pkgs.fetchurl {
              url = "https://static.dev.sifive.com/dev-tools/${toolchainName}.tar.gz";
              hash = "sha256-7tZmSLH7H4l5DV4w9Mziybiqne/d+jwHA4erKFifMic=";
            };
            nativeBuildInputs = [ pkgs.autoPatchelfHook ];
            buildInputs = with pkgs; [
              stdenv.cc.cc.lib
              zlib
              expat
              ncurses
            ];
            # gdb links against an old libpython; we don't need it.
            autoPatchelfIgnoreMissingDeps = true;
            dontConfigure = true;
            dontBuild = true;
            dontStrip = true;
            installPhase = ''
              mkdir -p $out
              cp -r . $out/
            '';
          };
        }
      );

      devShells = forAllSystems (
        pkgs:
        let
          inherit (pkgs) lib;
          legacy = nixpkgs-legacy.legacyPackages.${pkgs.stdenv.hostPlatform.system};
          toolchain = self.packages.${pkgs.stdenv.hostPlatform.system}.sifive-riscv-toolchain or null;
        in
        {
          default = pkgs.mkShell {
            packages =
              with pkgs;
              [
                # Synthesis / place & route / bitstreams
                legacy.yosys
                nextpnr # ice40, ecp5, gowin, himbaechel
                icestorm # icepack, iceprog, ...
                trellis # ecppack (ULX3S / ECP5)
                openfpgaloader

                # Simulation
                legacy.iverilog
                verilator
                gtkwave

                # Build & misc
                gnumake
                gcc
                wget
                picocom
                (python3.withPackages (ps: [
                  ps.pyserial
                  ps.apycula # gowin_pack (Tang Nano 9K)
                ]))
              ]
              ++ lib.optional (toolchain != null) toolchain;

            shellHook = lib.optionalString (toolchain != null) ''
              # Point the FemtoRV firmware Makefiles at the Nix-provided toolchain
              # instead of letting them wget an unpatched binary.
              tc_dir="$PWD/FemtoRV/FIRMWARE/TOOLCHAIN"
              if [ -d "$PWD/FemtoRV/FIRMWARE" ]; then
                mkdir -p "$tc_dir"
                ln -sfn ${toolchain} "$tc_dir/${toolchainName}"
              fi
            '';
          };
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-rfc-style);
    };
}
