# Verification Commands (Host OS: macOS / Shell: zsh)

```sh
# 1. Build the local image via Docker daemon (which has host network access for package resolution)
docker build -t mailu-admin-local:latest .
# 2. Launch the container stack
docker compose up -d
# 3. Verify healthcheck status
docker compose ps
# 4. Probe local admin UI endpoint
curl -sv -o /dev/null http://127.0.0.1:8080/ui
# 5. Verify process privilege drop (confirm Gunicorn runs as UID 1000)
docker compose exec mailu-admin ps aux
```