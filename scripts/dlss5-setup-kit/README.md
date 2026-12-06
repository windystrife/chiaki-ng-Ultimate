# chiaki-ng DLSS 5 setup kit

`setup.cmd` runs `setup-dlss5.ps1`. It installs a chiaki-ng DLSS 5 release on Windows and sets up DLSS 5 and DLSS Frame
Generation for the graphics card: NVIDIA RTX directly, AMD Radeon through NeuralHub. On AMD it also writes the
configuration that runs fastest with chiaki-ng. The header of `setup-dlss5.ps1` lists every step and option; the guide
in `docs/guide` (a PDF in each release) explains it for users.

The kit bundles no NVIDIA DLSS NR runtime (`nvngx_dlssnr.dll`), no NeuralHub and no MFG Unlocker. It downloads them
at run time from their own sources and checks their SHA-256 digests.

## Making the kits for a release

1. Build the guide PDFs in `docs\guide`:
   `.\build.ps1 -Credit 'GTA VI © Rockstar Games. Ảnh chụp màn hình để minh họa.'` and
   `.\build.ps1 -Lang en -Credit 'GTA VI © Rockstar Games. Screenshots for illustration.'`
2. Put the release's `chiaki-ng-<tag>-win_x64-portable.zip` and `SHA256SUMS.txt` in a folder, then run
   `.\make-kit.ps1 -Tag <tag> -Files <that folder> -Out <new folder>`.
3. Upload `chiaki-dlss5-setup.zip`, `chiaki-dlss5-setup-full.zip` and the two PDFs from the output folder to the release.
