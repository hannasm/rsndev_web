# rsndev_web

Static personal website, hosted with Nginx. Local tooling uses PowerShell 7.4+;
no Node.js or additional PowerShell modules are required.

## Local Nginx with Docker

Start a local Docker engine in Linux-container mode, then run:

```powershell
./scripts/Start-Nginx.ps1
# Open http://127.0.0.1:8080/#resume; Ctrl+C stops the container.

# Background operation, optionally using another port:
./scripts/Start-Nginx.ps1 -Port 8090 -Detached
docker logs rsndev-web
docker stop rsndev-web
```

The default image is `nginx:stable-alpine`; Docker pulls it if missing. Use `-Image`
for another tag or digest and `-ContainerName` for another instance. The script
checks Nginx syntax and HTTP readiness, binds only to `127.0.0.1`, and refuses to
replace existing containers. Stopped containers are automatically removed.

The entire repository is bind-mounted read-only at `/usr/share/nginx/html`, and
`nginx.local.conf` is mounted at `/etc/nginx/nginx.conf`. There is no staging copy.
**Refresh the browser after edits or resume rebuilds**; new files and directories
are available immediately. Restart the container after changing Nginx configuration.
Private packages and source files are present inside the container, but Nginx
blocks dot-directories (including Git and private packages) and the configured
source directories from HTTP access. Git ignore rules do not control web access.

`nginx.local.conf` provides local HTTP settings independently of the existing
machine-specific `nginx.conf` and its TLS certificates. Some pages load remote
assets, so local hosting does not imply fully offline operation.

A Docker-free loopback preview is also available:

```powershell
./scripts/Start-ResumePreview.ps1
```

## Resume publishing

The root [resume.html](resume.html) remains the generated public resume. `/resume`
and `/#resume` still display it. Supporting sources, scripts, styles, browser code,
exports, dependencies, and documentation now live in [resume/](resume/README.md).

```powershell
# Refresh standard HTML, JSON, PDF, and Word with installed Chrome/Edge.
./resume/scripts/Build-ResumeExports.ps1

# Also regenerate a trusted installed package (replace the example path).
./resume/scripts/Build-ResumeExports.ps1 -PrivatePackagePath resume/.private-resume/example -RefreshPrivateArchive
```

Public files are `resume/sean_hanna_resume_full.pdf` and
`resume/sean_hanna_resume_full.docx`. Browser download controls append the UTC
click/export time, for example `sean_hanna_resume_full_20261201T163240Z.pdf`.
Without JavaScript, the PDF link uses the stable filename.

The confidential package is ignored under `resume/.private-resume/`. Both preview
servers and Nginx deny private/source URLs. Git ignores alone are not access
control; the local container uses `nginx.local.conf` to restrict HTTP access. For other deployments,
exclude private/source directories and apply the server rules. Nothing here
reconfigures an existing production Nginx installation.
