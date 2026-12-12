#!/usr/bin/env python3
"""Pasang manual hook KernelSU Next (branch legacy) ke kernel universal9830.
Jalankan dari root source kernel. Aman dijalankan berulang."""
import re, sys

def patch(path, anchor, decl, call, where="brace"):
    s = open(path, newline="").read()
    name = re.search(r"(ksu_handle_\w+)\(", decl).group(1)
    if name in s:
        print(f"[=] {path}: sudah terpasang"); return
    m = list(re.finditer(anchor, s, re.M))
    if len(m) != 1:
        sys.exit(f"[!] {path}: anchor cocok {len(m)}x, source berubah. Berhenti.")
    start = m[0].start()
    pos = s.index("\n{\n", start) + 3
    if where != "brace":                 # sisipkan setelah blok deklarasi variabel
        pos = s.index(where, pos)
    s = (s[:start] + "#ifdef CONFIG_KSU\n" + decl + "\n#endif\n\n" + s[start:pos]
         + "#ifdef CONFIG_KSU\n" + call + "\n#endif\n" + s[pos:])
    open(path, "w", newline="").write(s)
    print(f"[+] {path}")

patch("fs/exec.c", r"^static int do_execveat_common\(",
      "extern int ksu_handle_execveat(int *fd, struct filename **filename_ptr,\n\t\t\t       void *argv, void *envp, int *flags);",
      "\tksu_handle_execveat(&fd, &filename, &argv, &envp, &flags);")

patch("fs/open.c", r"^long do_faccessat\(",
      "extern int ksu_handle_faccessat(int *dfd, const char __user **filename_user,\n\t\t\t\tint *mode, int *flags);",
      "\tksu_handle_faccessat(&dfd, &filename, &mode, NULL);",
      where="\tif (mode & ~S_IRWXO)")

patch("fs/read_write.c", r"^SYSCALL_DEFINE3\(read,",
      "extern void ksu_handle_sys_read(unsigned int fd);",
      "\tksu_handle_sys_read(fd);")

stat_decl = "extern int ksu_handle_stat(int *dfd, const char __user **filename_user,\n\t\t\t   int *flags);"
s = open("fs/stat.c", newline="").read()
if "ksu_handle_stat" in s:
    print("[=] fs/stat.c: sudah terpasang")
else:
    call = "#ifdef CONFIG_KSU\n\tksu_handle_stat(&dfd, &filename, &flag);\n#endif\n"
    pat = r"(^SYSCALL_DEFINE4\((?:newfstatat|fstatat64), int, dfd,[\s\S]*?\n)(\terror = vfs_fstatat\()"
    s, n = re.subn(pat, lambda m: m[1] + call + m[2], s, flags=re.M)
    if n != 2:
        sys.exit(f"[!] fs/stat.c: ketemu {n} titik, seharusnya 2. Berhenti.")
    i = s.index("#if !defined(__ARCH_WANT_STAT64) || defined(__ARCH_WANT_SYS_NEWFSTATAT)")
    s = s[:i] + "#ifdef CONFIG_KSU\n" + stat_decl + "\n#endif\n\n" + s[i:]
    open("fs/stat.c", "w", newline="").write(s)
    print("[+] fs/stat.c")

patch("kernel/reboot.c", r"^SYSCALL_DEFINE4\(reboot,",
      "extern int ksu_handle_sys_reboot(int magic1, int magic2, unsigned int cmd,\n\t\t\t\t void __user **arg);",
      "\tksu_handle_sys_reboot(magic1, magic2, cmd, &arg);",
      where="\t/* We only trust the superuser")
