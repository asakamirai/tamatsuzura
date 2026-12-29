#!/usr/bin/env python3
"""Static lint checks for TamaTsuzura (OpenAPI schema, CSS modules/vars, JSON files)."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Set, Tuple

ROOT_DIR = Path(__file__).resolve().parent.parent


def load_yaml_no_duplicates(path: Path) -> Any:
    try:
        import yaml  # type: ignore
    except ImportError as exc:
        raise RuntimeError(
            "PyYAML (python3-yaml) is required for OpenAPI schema validation."
        ) from exc

    class UniqueKeyLoader(yaml.SafeLoader):
        pass

    def construct_mapping(loader: yaml.SafeLoader, node: Any, deep: bool = False) -> Dict[Any, Any]:
        mapping: Dict[Any, Any] = {}
        for key_node, value_node in node.value:
            key = loader.construct_object(key_node, deep=deep)
            if key in mapping:
                raise yaml.constructor.ConstructorError(
                    "while constructing a mapping",
                    node.start_mark,
                    f"found duplicate key {key!r}",
                    key_node.start_mark,
                )
            mapping[key] = loader.construct_object(value_node, deep=deep)
        return mapping

    UniqueKeyLoader.add_constructor(
        yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG,
        construct_mapping,
    )
    with path.open("r", encoding="utf-8") as fh:
        return yaml.load(fh, Loader=UniqueKeyLoader)


def check_openapi(errors: List[str]) -> None:
    spec_path = ROOT_DIR / "docs" / "api" / "openapi.yaml"
    if not spec_path.is_file():
        errors.append(f"OpenAPI spec missing: {spec_path.relative_to(ROOT_DIR)}")
        return

    try:
        doc = load_yaml_no_duplicates(spec_path)
    except Exception as exc:
        errors.append(f"OpenAPI YAML parse error in {spec_path.relative_to(ROOT_DIR)}: {exc}")
        return

    if not isinstance(doc, dict):
        errors.append("OpenAPI root document must be a mapping")
        return

    version = doc.get("openapi")
    if not isinstance(version, str) or not re.match(r"^3\.(0|1)\.\d+$", version):
        errors.append(f"OpenAPI 'openapi' field must be 3.0.x or 3.1.x (got: {version!r})")

    info = doc.get("info")
    if not isinstance(info, dict) or not info.get("title") or not info.get("version"):
        errors.append("OpenAPI 'info' must define non-empty 'title' and 'version'")

    paths = doc.get("paths")
    if not isinstance(paths, dict) or not paths:
        errors.append("OpenAPI 'paths' must be a non-empty mapping")
        return

    http_methods = {"get", "put", "post", "delete", "options", "head", "patch", "trace"}
    components = doc.get("components") if isinstance(doc.get("components"), dict) else {}

    def resolve_json_pointer(ref: str) -> Tuple[bool, Any]:
        if ref.startswith("http://") or ref.startswith("https://"):
            return True, None
        if not ref.startswith("#/"):
            return False, None
        parts = ref[2:].split("/")
        cur: Any = doc
        for raw_part in parts:
            part = raw_part.replace("~1", "/").replace("~0", "~")
            if isinstance(cur, dict) and part in cur:
                cur = cur[part]
            elif isinstance(cur, list) and part.isdigit():
                idx = int(part)
                if 0 <= idx < len(cur):
                    cur = cur[idx]
                else:
                    return False, None
            else:
                return False, None
        return True, cur

    def walk_refs(obj: Any, ctx: str, parent_key: str = "") -> None:
        if isinstance(obj, dict):
            if "$ref" in obj and parent_key != "properties":
                ref = obj["$ref"]
                ok = isinstance(ref, str) and resolve_json_pointer(ref)[0]
                if not ok:
                    errors.append(f"OpenAPI unresolved or malformed $ref {ref!r} at {ctx}")
            for k, v in obj.items():
                walk_refs(v, f"{ctx}.{k}", k)
        elif isinstance(obj, list):
            for idx, item in enumerate(obj):
                walk_refs(item, f"{ctx}[{idx}]", "")

    walk_refs(doc, "root")

    def collect_path_param_names(param_list: Any) -> Set[str]:
        names: Set[str] = set()
        if not isinstance(param_list, list):
            return names
        for item in param_list:
            resolved = item
            if isinstance(item, dict) and "$ref" in item and isinstance(item["$ref"], str):
                ok, target = resolve_json_pointer(item["$ref"])
                resolved = target if ok else None
            if isinstance(resolved, dict) and resolved.get("in") == "path" and isinstance(resolved.get("name"), str):
                names.add(resolved["name"])
        return names

    operation_count = 0
    for path_key, path_item in paths.items():
        if not isinstance(path_key, str) or not path_key.startswith("/"):
            errors.append(f"OpenAPI path key must start with '/': {path_key!r}")
            continue
        if not isinstance(path_item, dict):
            errors.append(f"OpenAPI path item must be a mapping: {path_key}")
            continue

        template_params = set(re.findall(r"\{([^{}]+)\}", path_key))
        path_level_params = collect_path_param_names(path_item.get("parameters"))

        for key, op in path_item.items():
            if key not in http_methods:
                continue
            operation_count += 1
            if not isinstance(op, dict):
                errors.append(f"OpenAPI operation {key.upper()} {path_key} must be a mapping")
                continue
            responses = op.get("responses")
            if not isinstance(responses, dict) or not responses:
                errors.append(f"OpenAPI operation {key.upper()} {path_key} missing non-empty 'responses'")
            op_params = path_level_params | collect_path_param_names(op.get("parameters"))
            missing_params = sorted(template_params - op_params)
            if missing_params:
                errors.append(
                    f"OpenAPI operation {key.upper()} {path_key} missing path parameter definition(s): {', '.join(missing_params)}"
                )

    if operation_count == 0:
        errors.append("OpenAPI specification defines zero HTTP operations")
    else:
        schema_count = len(components.get("schemas", {})) if isinstance(components.get("schemas"), dict) else 0
        print(
            f"[lint-static] OpenAPI OK: {len(paths)} paths, {operation_count} operations, {schema_count} component schemas"
        )


def strip_css_comments_and_strings(css: str, rel_path: str, errors: List[str]) -> str:
    out: List[str] = []
    i = 0
    n = len(css)
    in_string: str | None = None
    while i < n:
        ch = css[i]
        if in_string is not None:
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == in_string:
                in_string = None
            out.append(" ")
            i += 1
            continue
        if ch == "/" and i + 1 < n and css[i + 1] == "*":
            end = css.find("*/", i + 2)
            if end == -1:
                errors.append(f"CSS unclosed comment in {rel_path}")
                break
            out.append(" ")
            i = end + 2
            continue
        if ch in ('"', "'"):
            in_string = ch
            out.append(" ")
            i += 1
            continue
        out.append(ch)
        i += 1
    if in_string is not None:
        errors.append(f"CSS unclosed string literal in {rel_path}")
    return "".join(out)


def check_css(errors: List[str]) -> None:
    web_dir = ROOT_DIR / "src" / "client" / "web"
    entry_names = ["styles.css", "styles-deferred.css", "styles-print.css"]
    entry_css_files = [web_dir / name for name in entry_names]
    styles_dir = web_dir / "styles"
    if not styles_dir.is_dir() or any(not p.is_file() for p in entry_css_files):
        errors.append("Expected src/client/web/{styles,styles-deferred,styles-print}.css and src/client/web/styles/")
        return

    canonical_layer_order = "@layer tokens, base, components, layout, density, utilities, print;"
    imported_files: Set[Path] = set()
    imported_by: dict[Path, str] = {}
    for entry_css in entry_css_files:
        entry_text = entry_css.read_text(encoding="utf-8")
        entry_no_comments = re.sub(r"/\*.*?\*/", " ", entry_text, flags=re.DOTALL)
        layer_pos = entry_no_comments.find(canonical_layer_order)
        if layer_pos < 0:
            errors.append(f"{entry_css.name} must declare canonical layer order: {canonical_layer_order}")
        first_import = re.search(r"@import\b", entry_no_comments)
        if layer_pos >= 0 and first_import and layer_pos > first_import.start():
            errors.append(
                f"{entry_css.name} must declare canonical @layer order before the first @import"
            )
        imported_rel = re.findall(
            r'@import\s+["\']([^"\']+)["\'](?:\s+layer(?:\([^)]*\))?)?\s*;',
            entry_no_comments,
        )
        for rel in imported_rel:
            target = (web_dir / rel).resolve()
            if not target.is_file():
                errors.append(f"{entry_css.name} @import target does not exist: {rel}")
            elif target in imported_by:
                errors.append(
                    f"Duplicate CSS module import {rel} in {entry_css.name} (already imported by {imported_by[target]})"
                )
            else:
                imported_files.add(target)
                imported_by[target] = entry_css.name

    style_modules = sorted(p.resolve() for p in styles_dir.rglob("*.css"))
    for mod in style_modules:
        if mod not in imported_files:
            errors.append(
                f"Orphaned CSS module not imported by styles*.css: {mod.relative_to(ROOT_DIR)}"
            )

    all_css_files = [*(p.resolve() for p in entry_css_files), *style_modules]
    defined_vars: Set[str] = set()
    referenced_vars: List[Tuple[str, str]] = []

    # Collect custom properties dynamically set from JS or Haskell inline styles
    for js_file in sorted(web_dir.rglob("*.js")):
        if "node_modules" in js_file.parts:
            continue
        js_txt = js_file.read_text(encoding="utf-8")
        defined_vars.update(re.findall(r"""setProperty\(\s*["'](--tt-[a-z0-9-]+)["']""", js_txt))
        defined_vars.update(re.findall(r"""["'](--tt-[a-z0-9-]+)["']\s*:""", js_txt))

    client_src_dir = ROOT_DIR / "src" / "client" / "src-core"
    if client_src_dir.is_dir():
        for hs_file in sorted(client_src_dir.rglob("*.hs")):
            hs_txt = hs_file.read_text(encoding="utf-8")
            # Ignore Haskell line comments before scanning string literals for CSS custom properties
            hs_code = "\n".join(
                line for line in hs_txt.splitlines() if not line.lstrip().startswith("--")
            )
            defined_vars.update(re.findall(r"""\(\s*"(--tt-[a-z0-9-]+)"\s*,""", hs_code))
            for lit in re.findall(r'"(?:\\.|[^"\\])*"', hs_code):
                defined_vars.update(re.findall(r"(--tt-[a-z0-9-]+)\s*:", lit))

    for css_file in all_css_files:
        rel_str = str(css_file.relative_to(ROOT_DIR))
        raw = css_file.read_text(encoding="utf-8")
        cleaned = strip_css_comments_and_strings(raw, rel_str, errors)
        depth = 0
        for ch in cleaned:
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth < 0:
                    errors.append(f"CSS unexpected closing brace '}}' in {rel_str}")
                    break
        if depth > 0:
            errors.append(f"CSS unclosed '{{' brace(s) (depth={depth}) in {rel_str}")

        defined_vars.update(re.findall(r"(--tt-[a-z0-9-]+)\s*:", cleaned))
        for m in re.finditer(r"var\(\s*(--tt-[a-z0-9-]+)\s*(?:,|\))", cleaned):
            var_name = m.group(1)
            # Allow fallback vars (e.g. var(--tt-foo, 0px)) since fallback handles unset runtime vars safely
            tail_char = cleaned[m.end() - 1]
            if tail_char == ")":
                referenced_vars.append((var_name, rel_str))

    seen_missing: Set[Tuple[str, str]] = set()
    for var_name, rel_str in referenced_vars:
        if var_name not in defined_vars and (var_name, rel_str) not in seen_missing:
            seen_missing.add((var_name, rel_str))
            errors.append(f"CSS undefined custom property {var_name} (without fallback) in {rel_str}")

    print(
        f"[lint-static] CSS OK: {len(all_css_files)} files checked, {len(defined_vars)} --tt-* custom properties indexed"
    )


def check_json_files(errors: List[str]) -> None:
    candidates = [
        ROOT_DIR / "src" / "client" / "web" / "package.json",
        ROOT_DIR / "src" / "client" / "web" / "manifest.webmanifest",
        ROOT_DIR / "e2e" / "package.json",
        ROOT_DIR / ".agents" / "hooks.json",
    ]
    e2e_lock = ROOT_DIR / "e2e" / "package-lock.json"
    if e2e_lock.is_file():
        candidates.append(e2e_lock)

    checked = 0
    for path in candidates:
        if not path.is_file():
            continue
        checked += 1
        try:
            with path.open("r", encoding="utf-8") as fh:
                json.load(fh)
        except Exception as exc:
            errors.append(f"Invalid JSON in {path.relative_to(ROOT_DIR)}: {exc}")
    print(f"[lint-static] JSON OK: {checked} files validated")


def check_ci_workflow(errors: List[str]) -> None:
    wf_path = ROOT_DIR / ".github" / "workflows" / "ci.yml"
    if not wf_path.is_file():
        return
    try:
        doc = load_yaml_no_duplicates(wf_path)
    except Exception as exc:
        errors.append(f"CI workflow YAML parse error in .github/workflows/ci.yml: {exc}")
        return
    if not isinstance(doc, dict) or not isinstance(doc.get("jobs"), dict) or not doc["jobs"]:
        errors.append("CI workflow .github/workflows/ci.yml must define a non-empty 'jobs' mapping")
        return
    print(f"[lint-static] CI workflow OK: {len(doc['jobs'])} jobs validated")


def main() -> int:
    errors: List[str] = []
    check_openapi(errors)
    check_css(errors)
    check_json_files(errors)
    check_ci_workflow(errors)
    if errors:
        for err in errors:
            print(f"[lint-static] ERROR: {err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
