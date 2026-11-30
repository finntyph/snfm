{
  description = "snfm - Super Nintendo File Manager (send_file, manage_files)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # The `sni` git submodule, pinned to the commit snfm references.
    # Update this rev when the submodule pointer changes.
    sni-src = {
      url = "github:alttpo/sni/9a27ef06a6bd2c8a46fa571e5ed8dc32434e3ea1";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, sni-src }:
    let
      inherit (nixpkgs) lib;
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f:
        lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      mkSnfm = pkgs: pkgs.stdenv.mkDerivation {
        pname = "snfm";
        version = self.shortRev or self.dirtyShortRev or "unstable";

        src = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [
            ./CMakeLists.txt
            ./src
            ./include
            ./icons
            ./snfm_config_example.yaml
            ./snfm_user_manual.md
          ];
        };

        nativeBuildInputs = with pkgs; [
          cmake
          ninja
          pkg-config
          protobuf        # protoc
          grpc            # grpc_cpp_plugin
          wrapGAppsHook3  # GTK env for the wxWidgets GUI
        ];

        buildInputs = with pkgs; [
          grpc
          protobuf
          yaml-cpp
          wxwidgets_3_2
          gtk3
          abseil-cpp
          c-ares
          re2
          openssl
          zlib
        ];

        postPatch = ''
          rm -rf sni
          cp -r --no-preserve=mode ${sni-src} sni

          # nixpkgs protobuf is shared-only
          substituteInPlace CMakeLists.txt \
            --replace-fail "set ( Protobuf_USE_STATIC_LIBS ON )" \
                           "set ( Protobuf_USE_STATIC_LIBS OFF )"

          # nixpkgs' wxGTK is autotools-built: use FindwxWidgets (wx-config)
          # instead of vcpkg's wxWidgetsConfig.cmake
          substituteInPlace CMakeLists.txt \
            --replace-fail "find_package(wxWidgets REQUIRED CONFIG COMPONENTS core base)" \
                           "find_package(wxWidgets REQUIRED COMPONENTS core base)"

          # Load gRPC (and thereby protobuf's own CMake config) before the
          # module-mode Protobuf lookup, to avoid duplicate-target errors
          substituteInPlace CMakeLists.txt \
            --replace-fail "find_package(Protobuf REQUIRED)" \
                           "find_package(gRPC CONFIG REQUIRED)
          find_package(Protobuf REQUIRED)"
        '';

        # CMakeLists.txt has no install() rules; cmake hook builds inside build/
        installPhase = ''
          runHook preInstall
          install -Dm755 send_file manage_files -t $out/bin
          install -Dm644 ../snfm_config_example.yaml ../snfm_user_manual.md \
            -t $out/share/doc/snfm
          runHook postInstall
        '';

        meta = {
          description = "Super Nintendo file manager and ROM launcher for SNI";
          homepage = "https://github.com/zig-for/snfm";
          license = lib.licenses.mit;
          mainProgram = "manage_files";
          platforms = lib.platforms.linux;
        };
      };
    in
    {
      packages = forAllSystems (pkgs: rec {
        snfm = mkSnfm pkgs;
        default = snfm;
      });

      apps = forAllSystems (pkgs:
        let pkg = self.packages.${pkgs.stdenv.hostPlatform.system}.snfm; in
        {
          default = {
            type = "app";
            program = lib.getExe pkg;
          };
          send_file = {
            type = "app";
            program = lib.getExe' pkg "send_file";
          };
        });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.snfm ];
          packages = [ pkgs.gdb ];
        };
      });
    };
}
