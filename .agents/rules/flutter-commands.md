---
trigger: always_on
---

# Flutter & Dart Command Guidelines (Windows Workspace)

In this monorepo (`E:\Project\anomali`), the Flutter project lives inside **`E:\Project\anomali\frontend`** (`frontend/`), and the TypeScript backend lives inside **`E:\Project\anomali\backend`** (`backend/`).

Running the `flutter` CLI (`flutter.bat`) directly from agent tool calls hangs indefinitely on cache lockfiles (`C:\src\flutter\bin\cache\flutter.bat.lock` / `lockfile`) and online version checks.

Follow these rules whenever verifying or working on Flutter/Dart code in this project:

1. **Do NOT run `flutter analyze`, `flutter test`, `flutter doctor`, or `flutter pub get` via agent `run_command`.** They will hang indefinitely inside the sandbox.
2. **Use `dart.exe` directly inside `e:\Project\anomali\frontend` for syntax, formatting, and static analysis:**
   - **Static analysis:** Redirect `LOCALAPPDATA` to a writable temporary/scratch directory so `.dartServer` does not fail with `Access is denied`, then run `dart.exe` from `frontend/`:
     ```powershell
     Set-Location e:\Project\anomali\frontend; $env:LOCALAPPDATA='<writable-temp-or-scratch-dir>'; C:\src\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics analyze
     ```
   - **Formatting check:**
     ```powershell
     Set-Location e:\Project\anomali\frontend; C:\src\flutter\bin\cache\dart-sdk\bin\dart.exe --suppress-analytics format lib test
     ```
3. **Running tests or the app locally:** When widget tests (`flutter test`) or app execution (`flutter run`) are needed, instruct the user to `cd frontend` and run them with `--no-version-check`:
   ```cmd
   cd frontend
   flutter --no-version-check test
   flutter --no-version-check run -d chrome
   ```
