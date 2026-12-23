#!/usr/bin/env -S PYTHONPATH=../../../tools/extract-utils python3
#
# SPDX-FileCopyrightText: 2024 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

import hashlib
import struct
import subprocess
import zlib
from pathlib import Path

from extract_utils.fixups_blob import (
    blob_fixup,
    blob_fixups_user_type,
)
from extract_utils.fixups_lib import (
    lib_fixup_remove,
    lib_fixups,
    lib_fixups_user_type,
)
from extract_utils.main import (
    ExtractUtils,
    ExtractUtilsModule,
)

namespace_imports = [
    'device/xiaomi/renoir',
    'hardware/qcom-caf/sm8350',
    'hardware/xiaomi',
    'vendor/qcom/opensource/display',
    'vendor/xiaomi/sm8350-common',
]

lib_fixups: lib_fixups_user_type = {
    **lib_fixups,
}


def enable_bt_iso(ctx, file, file_path, *args, **kwargs):
    # The image digest pins the FAT layout and the HSP 2.0 00602 patch.
    target = 'fabcca93ed5acc5e36e2b770a984465cbcd967c0'
    image = bytearray(Path(file_path).read_bytes())
    digest = hashlib.sha1(image).hexdigest()
    if digest == target:
        return
    if digest not in (
        '9193c340fc1813f6ff9cf8e39cfc675c1363ba5e',  # stock
        '9b8b529a1883c25a68c1fee407b324b80e38c406',  # ISO NVM only
    ):
        raise ValueError('Unexpected bluetooth.img layout')

    # Only the default hpnv20.bin is used on Renoir (board ID 00).
    nvm = 327 * 4096 + 2981
    image[nvm:nvm + 8] = bytes.fromhex('ff f9 01 ff 8e 00 00 00')

    # hpbtfw20.tlv occupies contiguous clusters 3-15. Map the linked
    # Thumb addresses relative to the payload, preserving both build IDs.
    fw = memoryview(image)[0xf000:0xf000 + 197376]
    base = int.from_bytes(fw[36:40], 'little')
    patches = Path(__file__).resolve().parent / 'bluetooth'
    for address, name in (
        (0x47724, 'cis_rounding.bin'),
        (0x477ec, 'cis_offset.bin'),
        (0x39d8a, 'iso_handoff.bin'),
    ):
        code = (patches / name).read_bytes()
        offset = 40 + address - base
        fw[offset:offset + len(code)] = code

    # The TLV stores the CRC before its final XOR, then a SHA-256 digest.
    crc = zlib.crc32(fw[40:-36]) ^ 0xffffffff
    fw[-36:-32] = crc.to_bytes(4, 'little')
    fw[-32:] = hashlib.sha256(fw[4:-32]).digest()
    if hashlib.sha1(image).hexdigest() != target:
        raise ValueError('Unexpected patched Bluetooth image')
    Path(file_path).write_bytes(image)


def fixup_qxperformance(ctx, file, file_path, *args, **kwargs):
    """Use normal vsync and unmodified frame times for multiple visible roots."""
    from pathlib import Path
    import re
    import subprocess
    import tempfile
    import zipfile

    tools = Path(__file__).resolve().parents[3] / 'prebuilts/extract-tools/common/smali'
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        src = root / 'smali'
        subprocess.run(['java', '-jar', str(tools / 'baksmali.jar'), 'd',
                        file_path, '-o', str(src)], check=True)
        cls = 'com/qualcomm/qti/QXPerformance/ScrollOptimizer'
        path = src / (cls + '.smali')
        code = path.read_text()
        if ' disableOptimizer(Z)V' in code:
            return
        # Keep tracking motion and vsync while disabled, but bypass pre-rendering.
        pos = code.index('.method ')
        code = code[:pos] + f""".field private static volatile sMultiRoot:Z

.method public static disableOptimizer(Z)V
    .locals 0
    sput-boolean p0, L{cls};->sMultiRoot:Z
    return-void
.end method

""" + code[pos:]
        for sig in ('shouldUseVsync()Z', 'getFrameDelay(J)J', 'getAdjustedAnimationClock(J)J'):
            marker = '.method public static ' + sig
            if code.count(marker) != 1:
                raise ValueError('Unexpected QXPerformance interface: ' + sig)
            code = code.replace(marker, '.method private static singleRoot_' + sig)
            if sig.endswith('Z'):
                fallback = 'const/4 v0, 0x1\n    return v0'
                regs, suffix = '', ''
            else:
                fallback = 'return-wide p0'
                regs, suffix = 'p0, p1', '-wide'
            code += f"""
{marker}
    .locals 2
    sget-boolean v0, L{cls};->sMultiRoot:Z
    if-eqz v0, :single
    {fallback}
    :single
    invoke-static {{{regs}}}, L{cls};->singleRoot_{sig}
    move-result{suffix} v0
    return{suffix} v0
.end method
"""
        path.write_text(code)
        dex = root / 'classes.dex'
        subprocess.run(['java', '-jar', str(tools / 'smali.jar'), 'a',
                        str(src), '-o', str(dex)], check=True)
        with zipfile.ZipFile(file_path) as jar:
            entries = [(i, jar.read(i)) for i in jar.infolist()]
        with zipfile.ZipFile(file_path, 'w') as jar:
            for info, data in entries:
                jar.writestr(info, dex.read_bytes() if info.filename == 'classes.dex' else data)


def fixup_qperformance(ctx, file, file_path, *args, **kwargs):
    """The 2.2 client stores both lock and hint handles in mHandle."""
    from pathlib import Path
    import subprocess
    import tempfile
    import zipfile

    tools = Path(__file__).resolve().parents[3] / 'prebuilts/extract-tools/common/smali'
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        src = root / 'smali'
        subprocess.run(['java', '-jar', str(tools / 'baksmali.jar'), 'd',
                        file_path, '-o', str(src)], check=True)
        perf = src / 'com/qualcomm/qti/Performance.smali'
        code = perf.read_text()
        if ' perfHintRelease()I' in code:
            return
        if ' perfLockRelease()I' not in code:
            raise ValueError('Unexpected QPerformance client')
        perf.write_text(code + """
.method public perfHintRelease()I
    .locals 1
    invoke-virtual {p0}, Lcom/qualcomm/qti/Performance;->perfLockRelease()I
    move-result v0
    return v0
.end method
""")
        dex = root / 'classes.dex'
        subprocess.run(['java', '-jar', str(tools / 'smali.jar'), 'a',
                        str(src), '-o', str(dex)], check=True)
        with zipfile.ZipFile(file_path) as jar:
            entries = [(i, jar.read(i)) for i in jar.infolist()]
        with zipfile.ZipFile(file_path, 'w') as jar:
            for info, data in entries:
                jar.writestr(info, dex.read_bytes() if info.filename == 'classes.dex' else data)


def fixup_wlan_regdb(ctx, file, file_path, *args, **kwargs):
    path = Path(file_path)
    data = bytearray(path.read_bytes())
    digest = hashlib.sha1(data).hexdigest()
    if digest == file.fixup_hash:
        return
    if digest != '5d5a47a4254ce69c6ea8f1ad58960e3553df0016':
        raise ValueError('Unexpected regulatory database')

    # HSP reads MHz from the two single-byte country bandwidth fields.
    # Keep zero values and leave the 16-bit rule and domain widths intact.
    for offset in range(2, 2 + 239 * 16, 16):
        data[offset + 12] = {0: 0, 1: 40, 2: 80, 3: 160}[data[offset + 12]]
        data[offset + 13] = {0: 0, 3: 160, 5: 160}[data[offset + 13]]

    # The XOR of all little-endian words must be 0xffff.
    checksum = 0xffff
    for (word,) in struct.iter_unpack('<H', data[2:]):
        checksum ^= word
    struct.pack_into('<H', data, 0, checksum)
    path.write_bytes(data)


def extract_lhdcv5_encoder(ctx, file_path, dump_dir):
    output = Path(dump_dir) / 'vendor/lib/rfsa/adsp/capi_v2_lhdcv5_enc.so'
    if output.is_file():
        return

    # Only the marble donor has the encoder at the offsets used by the generator.
    image = Path(file_path)
    if image.stat().st_size != 275271680:
        return
    with image.open('rb') as source:
        digest = hashlib.file_digest(source, 'sha256').hexdigest()
    if digest != '784ce043e8e1f8153af468878ce0fde1f5fd4655e170b9ca9832925426c5e9ec':
        return

    generator = Path(__file__).resolve().parent / 'tools/lhdcv5/run.sh'
    subprocess.run([generator, image, output], check=True)


blob_fixups: blob_fixups_user_type = {
    'system_ext/etc/seccomp_policy/perfservice.policy': blob_fixup().patch_file(
        'blob-patches/perfservice.policy.patch'
    ),
    'system/framework/QXPerformance.jar': blob_fixup().call(fixup_qxperformance),
    'system/framework/QPerformance.jar': blob_fixup().call(fixup_qperformance),
    'vendor/firmware/regdb_xiaomi.bin': blob_fixup().call(
        fixup_wlan_regdb, need_tmp_dir=False
    ),
    'vendor/etc/acdbdata/adsp_avs_config.acdb': blob_fixup()
        # Extend the AMDB and MREGINFO chunk sizes for the new entry.
        .sig_replace('41 4d 44 42 00 00 00 00 a8 03 00 00 a8 03 00 00',
                     '41 4d 44 42 00 00 00 00 44 04 00 00 44 04 00 00')
        .sig_replace('4d 52 45 47 49 4e 46 4f 7c 03 00 00',
                     '4d 52 45 47 49 4e 46 4f 18 04 00 00')
        # Append the on-demand AMDB entry for encoder 0x1000b405.
        .binary_regex_replace(rb'\Z', bytes.fromhex(
            '01000000 10000000 01000000 9c000000 '
            'b0310100 01000000 18000000 02000000 05b40010 00000000 '
            'b1310100 01000000 10000000 01000000 '
            'b2310100 01000000 48000000 02000000 18000000 '
            '63617069 5f76325f 6c686463 76355f65 6e632e73 6f000000 '
            '14000000 63617069 5f76325f 6c686463 76355f65 6e630000 00000000 '
            'b3310100 01000000 1c000000 0c000000 4c484443 5f56355f 454e4300'
        )),
    'bluetooth.img': blob_fixup().call(enable_bt_iso, need_tmp_dir=False),
    'vendor/lib64/libwa_sat.so': blob_fixup()
        .binary_regex_replace(rb'/system/lib64\x00', b'/vendor/lib64\x00'),
    'vendor/etc/camera/pureShot_parameter.xml': blob_fixup()
        .regex_replace(r'=(\d+)>', r'="\1">'),
    'vendor/lib64/hw/camera.qcom.so': blob_fixup()
        .binary_regex_replace(b'\x73\x74\x5F\x6C\x69\x63\x65\x6E\x73\x65\x2E\x6C\x69\x63', b'\x63\x61\x6D\x65\x72\x61\x5F\x63\x6E\x66\x2E\x74\x78\x74')
        .add_needed('libprocessgroup_shim.so'),
    'vendor/lib64/hw/camera.xiaomi.so': blob_fixup()
        .sig_replace('5e 07 00 94', '1F 20 03 D5'),
    'vendor/lib64/hw/com.qti.chi.override.so': blob_fixup()
        .add_needed('libprocessgroup_shim.so'),
    ('vendor/lib64/libalAILDC.so', 'vendor/lib64/libalLDC.so', 'vendor/lib64/libalhLDC.so'): blob_fixup()
        .clear_symbol_version('AHardwareBuffer_allocate')
        .clear_symbol_version('AHardwareBuffer_describe')
        .clear_symbol_version('AHardwareBuffer_lock')
        .clear_symbol_version('AHardwareBuffer_release')
        .clear_symbol_version('AHardwareBuffer_unlock'),
    'vendor/lib64/libanc_dc_plugin_xiaomi_v2.so': blob_fixup()
        .add_needed('libc++_shared.so'),
    'vendor/lib/hw/audio.primary.lahaina.so': blob_fixup()
        .replace_needed('libaudioroute.so', 'libaudioroute-v34.so')
        .replace_needed('libtinycompress.so', 'libtinycompress_renoir.so'),
    'vendor/lib/libaudioroute_ext.so': blob_fixup()
        .replace_needed('libaudioroute.so', 'libaudioroute-v34.so'),
    'vendor/lib64/libarcsoft_hdrplus_hvx_stub.so': blob_fixup()
        .clear_symbol_version('remote_handle_close')
        .clear_symbol_version('remote_handle_invoke')
        .clear_symbol_version('remote_handle_open'),
    ('vendor/lib64/libarcsoft_super_night_raw.so', 'vendor/lib64/libmialgo_pureShot.so', 'vendor/lib64/libmialgo_rfs.so'): blob_fixup()
        .clear_symbol_version('remote_handle64_close')
        .clear_symbol_version('remote_handle64_invoke')
        .clear_symbol_version('remote_handle64_open')
        .clear_symbol_version('remote_register_buf_attr')
        .clear_symbol_version('remote_session_control')
        .clear_symbol_version('rpcmem_alloc')
        .clear_symbol_version('rpcmem_free')
        .clear_symbol_version('rpcmem_to_fd'),
    'vendor/lib64/libmialgoengine.so': blob_fixup()
        .add_needed('libprocessgroup_shim.so'),
    'vendor/lib64/vendor.xiaomi.hardware.cameraperf@1.0-impl.so': blob_fixup()
        .sig_replace('21 00 80 52 7c 00 00 94', '21 00 80 52 1F 20 03 D5'),
}


module = ExtractUtilsModule(
    'renoir',
    'xiaomi',
    blob_fixups=blob_fixups,
    lib_fixups=lib_fixups,
    namespace_imports=namespace_imports,
    extract_fns={r'^modem\.img$': extract_lhdcv5_encoder},
    add_firmware_proprietary_file=True,
)

if __name__ == '__main__':
    utils = ExtractUtils.device_with_common(
        module, 'sm8350-common', module.vendor
    )
    utils.run()
