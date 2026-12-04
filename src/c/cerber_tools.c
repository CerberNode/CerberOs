#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysinfo.h>
#include <unistd.h>

typedef struct {
    const char *path;
    int need_write;
    const char *desc;
} fs_check_item_t;

static int cmd_sysinfo(void) {
    struct sysinfo info;
    if (sysinfo(&info) != 0) {
        perror("sysinfo");
        return 1;
    }

    long total_seconds = info.uptime;
    long hours = total_seconds / 3600;
    long minutes = (total_seconds % 3600) / 60;
    printf("Uptime: %ld hours %ld mins\n", hours, minutes);

    long num_cores = sysconf(_SC_NPROCESSORS_ONLN);
    if (num_cores == -1) {
        perror("sysconf");
    } else {
        printf("Available CPU cores: %ld\n", num_cores);
    }

    double total_ram = (double)info.totalram * info.mem_unit / (1024.0 * 1024.0);
    double free_mb   = (double)info.freeram  * info.mem_unit / (1024.0 * 1024.0);
    double swap_total = (double)info.totalswap * info.mem_unit / (1024.0 * 1024.0);
    double swap_free  = (double)info.freeswap  * info.mem_unit / (1024.0 * 1024.0);

    printf("RAM:  total: %.2f MB | free: %.2f MB\n", total_ram, free_mb);
    printf("Swap: total: %.2f MB | free: %.2f MB\n", swap_total, swap_free);
    return 0;
}

static int cmd_topmem(void) {
    DIR *dir = opendir("/proc");
    if (!dir) {
        perror("opendir");
        return 1;
    }

    long page_size_kb = sysconf(_SC_PAGESIZE) / 1024;
    if (page_size_kb <= 0) {
        page_size_kb = 4;
    }

    struct dirent *entry;
    printf("%-10s %-20s %s\n", "PID", "NAME", "RSS");

    while ((entry = readdir(dir)) != NULL) {
        if (!isdigit((unsigned char)entry->d_name[0])) {
            continue;
        }

        char path[288];
        snprintf(path, sizeof(path), "/proc/%s/statm", entry->d_name);

        FILE *f = fopen(path, "r");
        if (!f) {
            continue;
        }

        long total_pages = 0, rss_pages = 0;
        if (fscanf(f, "%ld %ld", &total_pages, &rss_pages) == 2) {
            char comm[64] = "unknown";
            snprintf(path, sizeof(path), "/proc/%s/comm", entry->d_name);
            FILE *fc = fopen(path, "r");
            if (fc) {
                if (fgets(comm, sizeof(comm), fc)) {
                    size_t len = strlen(comm);
                    if (len > 0 && comm[len - 1] == '\n') {
                        comm[len - 1] = '\0';
                    }
                }
                fclose(fc);
            }
            printf("%-10s %-20s %ld KB\n", entry->d_name, comm, rss_pages * page_size_kb);
        }
        fclose(f);
    }

    closedir(dir);
    return 0;
}

static int cmd_watch_ram(void) {
    struct sysinfo ram;
    while (true) {
        if (sysinfo(&ram) == 0) {
            double total_ram = (double)ram.totalram * ram.mem_unit / (1024.0 * 1024.0);
            double free_mb   = (double)ram.freeram  * ram.mem_unit / (1024.0 * 1024.0);
            double swap_total = (double)ram.totalswap * ram.mem_unit / (1024.0 * 1024.0);
            double swap_free  = (double)ram.freeswap  * ram.mem_unit / (1024.0 * 1024.0);

            printf("\033[H\033[J");
            printf("RAM:  total: %.2f MB | free: %.2f MB\n", total_ram, free_mb);
            printf("Swap: total: %.2f MB | free: %.2f MB\n", swap_total, swap_free);
            printf("(Ctrl+C to exit)\n");
            fflush(stdout);
        }
        sleep(1);
    }
    return 0;
}

static int cmd_check_fs(void) {
    static const fs_check_item_t items[] = {
        { "/proc",           0, "virtual filesystem for processes and the kernel" },
        { "/sys",            0, "virtual filesystem for devices and kernel parameters" },
        { "/dev",            0, "device file directory" },
        { "/tmp",            1, "temporary files (write access required)" },
        { "/home",           0, "user home directories" },
        { "/var/lib/cerber", 0, "Cerber state database" },
        { "/etc/passwd",     0, "user base" },
        { "/etc/group",      0, "group database" },
        { "/etc/os-release", 0, "OS metadata" },
    };

    const size_t count = sizeof(items) / sizeof(items[0]);
    int errors = 0;

    printf("=== CerberOs Filesystem Check ===\n");
    for (size_t i = 0; i < count; i++) {
        struct stat st;
        if (stat(items[i].path, &st) != 0) {
            printf("  [MISS]     %-18s — %s\n", items[i].path, items[i].desc);
            errors++;
            continue;
        }

        int mode = R_OK | (items[i].need_write ? W_OK : 0);
        if (access(items[i].path, mode) != 0) {
            printf("  [NOACCESS] %-18s — %s\n", items[i].path, items[i].desc);
            errors++;
            continue;
        }

        printf("  [OK]       %-18s — %s\n", items[i].path, items[i].desc);
    }

    return (errors == 0) ? 0 : 1;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Usage: cerber-tools <sysinfo|topmem|watch-ram|check-fs>\n");
        return 1;
    }
    if (strcmp(argv[1], "sysinfo") == 0) {
        return cmd_sysinfo();
    }
    if (strcmp(argv[1], "topmem") == 0) {
        return cmd_topmem();
    }
    if (strcmp(argv[1], "watch-ram") == 0) {
        return cmd_watch_ram();
    }
    if (strcmp(argv[1], "check-fs") == 0) {
        return cmd_check_fs();
    }
    fprintf(stderr, "Unknown command: %s\n", argv[1]);
    return 1;
}
