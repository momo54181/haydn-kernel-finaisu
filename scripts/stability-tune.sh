#!/bin/bash
# stability-tune.sh - 稳定性补丁(构建时应用到内核树)
#
# 用法: bash scripts/stability-tune.sh <kernel_dir> [verify]
#
# 来源: hushangda/android_kernel_xiaomi_sm8350_venus @ 5d8a2f29
#       "venus: fix hrtimer hotplug and backport seven stability fixes"
# 只挑选与本树相关的 5 项(selftest 脚本未取):
#   s01-f2fs-node-nat-locks     : f2fs_need_inode_block_update() 读 NAT 树补 node_write 锁;
#                                 fsync 重试路径补 page mapping 检查(NAT/checkpoint 竞态)
#   s02-hrtimer-hotplug-online  : 避免往正在下线的 CPU 上 arm 定时器, 改用 per-CPU CSD
#                                 远程重编程(CPU hotplug / suspend-resume 挂死)
#   s03-rt-pushable-self-ipi    : RT 任务可推送性 + self-IPI
#   s04-erofs-atomic-context    : in_atomic() 换成显式 rcu_preempt_depth/preemptible 判定
#                                 (本树无 PCPU_KTHREAD 分支, 已适配)
#   s05-zram-writeback-lock     : zram 写回尺寸加锁
#
# 补丁针对 C-L-Org/android_kernel_xiaomi_sm8350_miyume@tracepoint(a0c72293) 适配并验证;
# 内核树漂移时 apply 显式失败, 不静默跳过。

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH_DIR="$SCRIPT_DIR/stability-patches"
KERNEL_DIR="${1:?usage: stability-tune.sh <kernel_dir> [verify]}"
MODE="${2:-apply}"
PATCHES="s01-f2fs-node-nat-locks.patch s02-hrtimer-hotplug-online.patch s03-rt-pushable-self-ipi.patch s04-erofs-atomic-context.patch s05-zram-writeback-lock.patch"

is_applied() {
    git -C "$KERNEL_DIR" apply --check --reverse "$PATCH_DIR/$1" >/dev/null 2>&1
}

FAIL=0
for p in $PATCHES; do
    if [ "$MODE" = "verify" ]; then
        if is_applied "$p"; then
            echo "stability gate: $p applied - OK"
        else
            echo "::error::$p NOT applied"
            FAIL=1
        fi
        continue
    fi
    if is_applied "$p"; then
        echo "stability: $p already applied, skip"
    elif git -C "$KERNEL_DIR" apply --check "$PATCH_DIR/$p" >/dev/null 2>&1; then
        git -C "$KERNEL_DIR" apply "$PATCH_DIR/$p" \
            && echo "stability: applied $p" || FAIL=1
    else
        echo "::error::$p does not apply (kernel tree drift?)"
        FAIL=1
    fi
done

[ "$FAIL" -eq 0 ] && echo "stability-tune $MODE: PASS" || exit 1
