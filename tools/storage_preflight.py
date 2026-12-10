"""Fail closed before disk-heavy developer work; no cleanup or relocation."""
from pathlib import Path
import shutil

SSD = Path('/Volumes/CrucialX10')
INTERNAL = Path('/System/Volumes/Data')
GIB = 1024 ** 3
MIN_INTERNAL = 15 * GIB
MIN_SSD = 30 * GIB


def require_free_space(internal_free, external_free):
    if internal_free < MIN_INTERNAL or external_free < MIN_SSD:
        raise ValueError(f'Storage preflight blocked: internal {internal_free / GIB:.1f} GiB, SSD {external_free / GIB:.1f} GiB free; require 15/30 GiB. Preserve data and recover space before retrying.')


def require_external_path(path, root=SSD):
    resolved = Path(path).expanduser().resolve()
    if not resolved.is_relative_to(root.resolve()):
        raise ValueError(f'Output must resolve onto the external SSD: {path}')
    return resolved


def preflight(outputs):
    if not SSD.is_mount() or SSD.stat().st_dev == INTERNAL.stat().st_dev:
        raise ValueError('External SSD is not mounted as a separate volume; refusing fallback to internal storage.')
    paths = [require_external_path(path) for path in outputs]
    require_free_space(shutil.disk_usage(INTERNAL).free, shutil.disk_usage(SSD).free)
    return paths
