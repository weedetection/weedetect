#!/usr/bin/env bash
set -euo pipefail

PUBLISH_WWWROOT="${1:?Uso: $0 <publish_wwwroot_dir> <expected_base_href>}"
EXPECTED_BASE_HREF="${2:?Uso: $0 <publish_wwwroot_dir> <expected_base_href>}"

errors=0

check_file() {
    local rel_path="$1"
    local full_path="${PUBLISH_WWWROOT}/${rel_path}"
    if [[ ! -f "$full_path" ]]; then
        echo "::error::Artefato obrigatório ausente: ${rel_path}"
        errors=$((errors + 1))
        return
    fi
    local size
    size=$(wc -c < "$full_path")
    if [[ "$size" -eq 0 && "$rel_path" != ".nojekyll" ]]; then
        echo "::error::Artefato obrigatório está vazio: ${rel_path}"
        errors=$((errors + 1))
        return
    fi
    echo "OK: ${rel_path} (${size} bytes)"
}

check_glob() {
    local description="$1"
    local pattern="$2"
    local count
    count=$(find "$PUBLISH_WWWROOT" -type f -path "${PUBLISH_WWWROOT}/${pattern}" | wc -l)
    if [[ "$count" -eq 0 ]]; then
        echo "::error::Nenhum arquivo encontrado para ${description} (padrão: ${pattern})"
        errors=$((errors + 1))
    else
        echo "OK: ${description} (${count} arquivo(s))"
    fi
}

echo "=== Validando publicação estática GitHub Pages em: ${PUBLISH_WWWROOT} ==="
echo "Base href esperado: ${EXPECTED_BASE_HREF}"

# 1. Estrutura SPA e GitHub Pages
check_file "index.html"
check_file "404.html"
check_file ".nojekyll"

for html_file in "index.html" "404.html"; do
    if [[ -f "${PUBLISH_WWWROOT}/${html_file}" ]]; then
        if ! grep -Fq "<base href=\"${EXPECTED_BASE_HREF}\"" "${PUBLISH_WWWROOT}/${html_file}"; then
            echo "::error::${html_file} não contém <base href=\"${EXPECTED_BASE_HREF}\""
            errors=$((errors + 1))
        else
            echo "OK: ${html_file} contém <base href=\"${EXPECTED_BASE_HREF}\""
        fi
    fi
done

# 2. Runtime Blazor WebAssembly e assemblies do app
check_file "_framework/blazor.webassembly.js"
check_glob "Runtime .NET WASM" "_framework/dotnet.native*.wasm"
check_glob "Assembly WeeDetect.Shared" "_framework/WeeDetect.Shared*.wasm"
check_glob "Assembly WeeDetect.Web" "_framework/WeeDetect.Web*.wasm"

# 3. Artefatos do modelo ONNX e configuração oficial
check_file "_content/WeeDetect.Shared/model/cannabis_health_int8.onnx"
check_file "_content/WeeDetect.Shared/model/model_config.json"

if [[ -f "${PUBLISH_WWWROOT}/_content/WeeDetect.Shared/model/model_config.json" ]]; then
    if command -v python3 >/dev/null 2>&1; then
        python3 - "${PUBLISH_WWWROOT}/_content/WeeDetect.Shared/model/model_config.json" <<'PYEOF'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    cfg = json.load(f)
assert cfg.get("output_activation") == "softmax", "output_activation != softmax"
assert cfg.get("output_name") == "probabilities", "output_name != probabilities"
assert isinstance(cfg.get("min_confidence"), (int, float)) and 0 < cfg["min_confidence"] <= 1
assert cfg.get("fallback_label_pt"), "fallback_label_pt ausente"
assert len(cfg.get("labels", [])) > 0, "labels vazias"
print(f"OK: model_config.json válido ({cfg['model_name']}, min_confidence={cfg['min_confidence']})")
PYEOF
    fi
fi

# 4. Binários do onnxruntime-web (WebGPU + WASM fallback)
check_file "_content/WeeDetect.Shared/onnxruntime/ort.webgpu.min.mjs"
check_glob "Binários WASM do onnxruntime-web" "_content/WeeDetect.Shared/onnxruntime/ort-wasm-*.wasm"
check_glob "Módulos MJS do onnxruntime-web" "_content/WeeDetect.Shared/onnxruntime/ort-wasm-*.mjs"

# 5. Módulos JS de interop e assets do MudBlazor
check_file "_content/WeeDetect.Shared/Inference/onnxRuntime.js"
check_file "_content/WeeDetect.Shared/Inference/preferences.js"
check_file "_content/WeeDetect.Shared/Hardware/camera.js"
check_file "_content/MudBlazor/MudBlazor.min.css"
check_file "_content/MudBlazor/MudBlazor.min.js"

if [[ "$errors" -gt 0 ]]; then
    echo "::error::Validação falhou com ${errors} erro(s)."
    exit 1
fi

echo "=== Todos os artefatos críticos do GitHub Pages foram validados com sucesso ==="
