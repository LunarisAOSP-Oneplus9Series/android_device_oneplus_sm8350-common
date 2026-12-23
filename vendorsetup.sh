#!/bin/bash

# Determine paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOP_DIR="$(cd "${SCRIPT_DIR}/../../.." && pwd)"
PATCH_DIR="${SCRIPT_DIR}/patches"

CLEANED_REPOS=""

apply_patch() {
    local rel_target="$1"
    local patch_file="$2"
    local name="$3"

    local target_dir="${TOP_DIR}/${rel_target}"
    local patch_path="${PATCH_DIR}/${patch_file}"

    if [ ! -d "${target_dir}" ]; then
        echo "[-] ${rel_target}: directory not found, skipping (${name})"
        return 0
    fi

    if [ ! -f "${patch_path}" ]; then
        echo "[-] ${patch_file}: patch file not found, skipping (${name})"
        return 0
    fi

    pushd "${target_dir}" >/dev/null || return 1

    # Check if this repository has already been checked/cleaned in this run
    case "${CLEANED_REPOS}" in
        *" ${rel_target} "*)
            # Already checked and cleaned once during this run; do not wipe subsequent patches
            ;;
        *)
            CLEANED_REPOS="${CLEANED_REPOS} ${rel_target} "
            if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
                echo "[*] ${rel_target}: Dirty changes detected. Restoring clean state..."
                git restore ./ 2>/dev/null || git checkout ./ 2>/dev/null
                git restore --staged ./ 2>/dev/null
                git clean -fd >/dev/null 2>&1
            fi
            ;;
    esac

    # Check and apply patch as dirty working-tree changes (NOT as a git commit)
    if git apply --reverse --check "${patch_path}" >/dev/null 2>&1; then
        echo "[+] ${rel_target}: Already applied / merged (${name})"
    elif git apply --check "${patch_path}" >/dev/null 2>&1; then
        git apply "${patch_path}"
        echo "[+] ${rel_target}: Successfully applied (${name})"
    else
        echo "========================================================================"
        echo " [!] ERROR: Failed to apply patch for ${rel_target}"
        echo " Patch Name: ${name}"
        echo " Patch File: ${patch_file}"
        echo " Details of failure:"
        git apply --check "${patch_path}"
        echo "========================================================================"
    fi

    popd >/dev/null
}

# Apply PowerTools HAL integration patches
apply_patch "hardware/google/pixel" "hardware_google_pixel_libperfmgr_release_disabled_requests.patch" "libperfmgr: release disabled boost requests" || { return 1 2>/dev/null || exit 1; }
apply_patch "hardware/lineage/interfaces" "hardware_lineage_interfaces_power_profile_hints.patch" "Power HAL: apply the selected device profile" || { return 1 2>/dev/null || exit 1; }

# Apply patches to system/core
apply_patch "system/core" "system_core_init_keep_adb_insecure.patch" "init: keep ro.adb.secure=0 when the build sets it (userdebug/eng adb without the Allow prompt)"

# Apply patches to frameworks/base
apply_patch "frameworks/base" "frameworks_base_camera2_high_speed_ranges_from_supported_target.patch" "camera2: take high speed fps ranges from a supported target"
apply_patch "frameworks/base" "frameworks_base_appwidget_no_state_load_while_locked.patch" "AppWidgetService: do not load or save widget state for a credential-locked user"
apply_patch "frameworks/base" "frameworks_base_camera2_remember_missing_vendor_tags.patch" "camera2: remember a metadata key whose tag does not exist to eliminate lookup flooding"
apply_patch "frameworks/base" "frameworks_base_alarm_manager_wake_only_epollwakeup.patch" "AlarmManager: only genuine wake alarms need kernel wakeup sources"
apply_patch "frameworks/base" "frameworks_base_textinterpolator_lockscreen_clock_glyph_exception.patch" "TextInterpolator: Catch and ignore inconsistent glyph layout exceptions in lockscreen clock"
apply_patch "frameworks/base" "frameworks_base_audio_bt_a2dp_sharing_software_route.patch" "BtHelper.getCodec(): while bluetooth.a2dp_sharing.active is set, report the A2DP device as AUDIO_FORMAT_OPUS (not in the offload port's encodedFormats) and count the sharing on/off change as a codec change, so audio policy moves the sink between the DSP offload port and the software Bluetooth module without a Bluetooth restart"
apply_patch "frameworks/base" "frameworks_base_settings_gameprops_early_bind_safety.patch" "Settings & GameProps: guard early process bind against premature SettingsProvider init and watch feature NPE"

# Apply patches to frameworks/native
apply_patch "frameworks/native" "frameworks_native_ahardwarebuffer_qti_p010_venus.patch" "libnativewindow: treat QTI YCbCr_420_P010_VENUS as YUV in lockPlanes"

# Apply patches to frameworks/av
apply_patch "frameworks/av" "frameworks_av_apm_spatialized_reroute_same_criteria.patch" "audio policy: checkSpatializedClientsReroute() uses the same spatialization criteria as getOutputForDevices() (spatializer output open, not direct/offload, no preferred mixer), so a 5.1 track on a direct A2DP output with spatial audio off is not invalidated on every route update (AOSP 5b48de04d619)"

apply_patch "hardware/qcom-caf/sm8350/audio" "hardware_qcom_caf_sm8350_audio_spkr_prot_thermalclient_soname.patch" "audio HAL spkr_prot_init(): dlopen libthermalclient.so by soname instead of the fixed /vendor/lib path, so a 64-bit libspkrprot finds the lib64 copy"
apply_patch "hardware/qcom-caf/sm8350/audio" "hardware_qcom_caf_sm8350_audio_close_pcm_on_failed_start.patch" "audio HAL start_output_stream(): close out->pcm when the start fails after the PCM was opened, so the next start does not find the device busy"
apply_patch "hardware/qcom-caf/sm8350/audio" "hardware_qcom_caf_sm8350_audio_spatializer_stream_hifi_usecase.patch" "audio HAL adev_open_output_stream(): an output opened FAST|DEEP_BUFFER (what libaudiohal sends for the spatializer stream to HALs below 7.1) takes the hifi usecase instead of the low-latency one the primary output holds"
apply_patch "hardware/qcom-caf/sm8350/audio" "hardware_qcom_caf_sm8350_audio_a2dp_no_speaker_fallback.patch" "audio HAL: do not route A2DP streams to speaker during disconnect or device switch" || { return 1 2>/dev/null || exit 1; }

# Apply Singularity Settings & Health HAL suspend audit fixes
apply_patch "packages/apps/Singularity" "packages_apps_singularity_playintegrityfix_lifecycle_safety.patch" "PlayIntegrityFix: guard coroutines and UI updates against detached fragment lifecycle"
apply_patch "packages/apps/Singularity" "packages_apps_singularity_device_settings_entries.patch" "Singularity: OnePlus settings and Additional security entries"
apply_patch "vendor/qcom/opensource/healthd-ext" "vendor_qcom_opensource_healthd_ext_disable_periodic_chores_slow.patch" "healthd-ext: disarm periodic 10-minute timerfd alarm in suspend on battery"
apply_patch "frameworks/base" "frameworks_base_allow_app_downgrade.patch" "PackageInstaller/PMS: allow installing a lower versionCode over an existing app instead of failing INSTALL_FAILED_VERSION_DOWNGRADE"
apply_patch "packages/apps/LineageParts" "lineageparts_advanced_reboot_default_on.patch" "Power menu settings: default the Advanced restart switch preference to checked, matching the PowerMenuUtils default"
apply_patch "frameworks/base" "frameworks_base_systemui_wifi_tile_state_follows_enabled.patch" "SystemUI Wi-Fi tile: state follows isWifiEnabled (ENABLING counts as on), disableWifi() clears the Scanning state, so tap and tile colour agree"
apply_patch "frameworks/base" "frameworks_base_locksettings_duress_credential.patch" "LockSettingsService: a credential matching the stored ax_duress_credential hash wipes user data instead of being verified; the hash is cleared whenever the lockscreen credential changes"
apply_patch "frameworks/av" "frameworks_av_camera_hidl_bt2020_override_is_hlg.patch" "cameraservice: complete the bare BT.2020 dataspace (0x60000) the OPLUS SM8350 HAL returns for an HLG video stream to BT.2020 HLG limited, so the recording carries the HLG transfer characteristic"
apply_patch "frameworks/av" "frameworks_av_camera_ext_load_once.patch" "CameraServiceExtFactory: try libcsextimpl.so once per boot and stay quiet when it is not installed, instead of a dlopen and two errors on every camera call"
apply_patch "frameworks/av" "frameworks_av_camera_logical_remap.patch" "CameraService: for apps picked in OnePlus Settings > Camera (default ro.camera.logical_remap.packages), camera 0 is the logical multi-camera ro.camera.logical_remap.id, so zoom crosses lenses without reopening the camera (CAMERA permission still required)"
apply_patch "frameworks/base" "frameworks_base_camera_logical_remap_hide_aux.patch" "Camera: hide the aux cameras from apps that get the logical multi-camera as camera 0"
apply_patch "frameworks/base" "frameworks_base_clipboard_strip_link_tracking.patch" "ClipboardService: strip tracking parameters (utm_*, fbclid, gclid, si, ...) from http(s) links in every copied clip, switchable with Settings.Secure aox_strip_link_tracking (default on)"
apply_patch "frameworks/base" "frameworks_base_permission_revoke_ad_id.patch" "AppIdPermissionPolicy: never grant com.google.android.gms.permission.AD_ID or android.permission.ACCESS_ADSERVICES_AD_ID, so apps get a zeroed advertising ID"
apply_patch "vendor/qcom/opensource/interfaces" "vendor_qcom_opensource_interfaces_bluetooth_audio_apex_bt.patch" "bluetooth_audio@2.0/2.1: make the HIDL libs available to com.android.bt instead of com.android.btservices (the pre-Android 16 Bluetooth APEX name, no longer a module), so the Bluetooth module's A2DP offload client can link them"
apply_patch "packages/modules/common" "packages_modules_common_allowed_deps_qti_bluetooth_audio.patch" "allowed_deps.txt: allow vendor.qti.hardware.bluetooth_audio@2.0/2.1 in updatable APEXes, linked by the Bluetooth module A2DP offload client"
apply_patch "frameworks/base" "frameworks_base_pdb_oem_unlock_default_on.patch" "PersistentDataBlockService: default OEM unlock to allowed when the FRP partition is blank/invalid (first boot or after a wipe), since there is no build-time seed for the OEM-unlock bit; the user can still turn it off in Settings"
apply_patch "packages/apps/PrivacySettings" "packages_apps_privacysettings_app_name.patch" "PrivacySettings: rename the app to Additional security"
apply_patch "frameworks/base" "frameworks_base_display_cutout.patch" "Display cutout: tell the apps again once the display knows the new cutout, so the status bar follows and comes back to its height; ship Hide and Render apps below cutout area"
apply_patch "frameworks/base" "frameworks_base_cachedappoptimizer_system_compaction_fallback.patch" "CachedAppOptimizer: system compaction falls back to process_madvise when memcg compaction is not available (no memory.reclaim before kernel 5.19), instead of failing on every system process"



# Apply vendor media & debloat patches
if [ -f "${TOP_DIR}/vendor/oplus/media/vendorscript.sh" ]; then
    bash "${TOP_DIR}/vendor/oplus/media/vendorscript.sh"
fi
