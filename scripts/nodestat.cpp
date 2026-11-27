// 星集控 · 服务器资源采样器（Stelarith Node Stat）
//
// 为什么在服务器上跑 C++：SSH 每轮重连要 7-9 秒（跨境握手），而读 /proc 只需微秒级。
// 一个常驻进程在本地按窗口做差分，每 interval 秒把一行 k=v 吐到 stdout，
// 由持久的 SSH 管道直接送到管理端，连接只建一次。
//
// 占用：常驻 RSS < 2 MB，每分钟醒一次读 4 个文件，全程无锁无线程。
//
// 编译：g++ -O2 -o /root/nodestat nodestat.cpp
// 运行：/root/nodestat 60
// 输出：CPU=5 MEM=53 MT=890 MU=474 DISK=18 DT=29 LOAD=0.05 UP=166000 NC=2
//       （CPU/MEM/DISK 为百分比，MT/MU 为 MB，DT 为根分区 GB，UP 为秒）

#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <unistd.h>
#include <sys/statvfs.h>

static void readCpu(unsigned long long *total, unsigned long long *idle) {
    FILE *f = fopen("/proc/stat", "r");
    if (!f) { *total = 0; *idle = 0; return; }
    char line[512];
    unsigned long long v[10] = {0};
    *total = 0;
    *idle = 0;
    if (fgets(line, sizeof line, f)) {
        sscanf(line, "cpu %llu %llu %llu %llu %llu %llu %llu %llu",
               &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7]);
        for (int i = 0; i < 8; i++) *total += v[i];
        *idle = v[3] + v[4];   // idle + iowait
    }
    fclose(f);
}

static void readMem(long *totalMb, long *usedMb) {
    FILE *f = fopen("/proc/meminfo", "r");
    long mt = 0, avail = -1;
    *totalMb = 0;
    *usedMb = 0;
    if (!f) return;
    char line[256];
    while (fgets(line, sizeof line, f)) {
        unsigned long long kb = 0;
        if (!strncmp(line, "MemTotal:", 9) && sscanf(line + 9, "%llu", &kb) == 1) mt = (long)kb;
        else if (!strncmp(line, "MemAvailable:", 13) && sscanf(line + 13, "%llu", &kb) == 1) avail = (long)kb;
    }
    fclose(f);
    if (avail < 0) avail = 0;
    *totalMb = mt / 1024;
    *usedMb = (mt - avail) / 1024;
}

static double readFileDouble(const char *path, int field) {
    FILE *f = fopen(path, "r");
    double v = 0.0;
    if (!f) return 0.0;
    char buf[256];
    if (fgets(buf, sizeof buf, f)) {
        char *p = buf;
        for (int i = 0; i < field; i++) {
            char *sp = strchr(p, ' ');
            if (!sp) break;
            p = sp + 1;
        }
        v = atof(p);
    }
    fclose(f);
    return v;
}

static void readNet(unsigned long long *rx, unsigned long long *tx) {
    FILE *f = fopen("/proc/net/dev", "r");
    *rx = 0;
    *tx = 0;
    if (!f) return;
    char line[512];
    fgets(line, sizeof line, f);   // 两行表头
    fgets(line, sizeof line, f);
    while (fgets(line, sizeof line, f)) {
        char ifname[64] = {0};
        if (sscanf(line, " %63[^:]", ifname) != 1) continue;
        if (!strcmp(ifname, "lo")) continue;      // 回环不算带宽
        char *colon = strchr(line, ':');
        if (!colon) continue;
        unsigned long long r = 0, t = 0;
        if (sscanf(colon + 1, "%llu %*u %*u %*u %*u %*u %*u %*u %llu", &r, &t) == 2) {
            *rx += r;
            *tx += t;
        }
    }
    fclose(f);
}

int main(int argc, char **argv) {
    int interval = 60;
    if (argc > 1) {
        interval = atoi(argv[1]);
        if (interval < 1) interval = 1;
    }

    unsigned long long t0 = 0, i0 = 0, t1 = 0, i1 = 0;
    unsigned long long rx0 = 0, tx0 = 0, rx1 = 0, tx1 = 0;
    readCpu(&t0, &i0);
    readNet(&rx0, &tx0);
    int first = 1;

    for (;;) {
        sleep(first ? 1 : interval);
        first = 0;
        readCpu(&t1, &i1);
        readNet(&rx1, &tx1);

        unsigned long long dt = t1 - t0;
        unsigned long long di = i1 - i0;
        int cpu = 0;
        if (dt > 0 && dt >= di) cpu = (int)(100ULL * (dt - di) / dt);

        long mt = 0, mu = 0;
        readMem(&mt, &mu);
        int mem = mt > 0 ? (int)(100 * mu / mt) : 0;

        int disk = 0;
        long dtGb = 0;
        struct statvfs sv;
        if (statvfs("/", &sv) == 0 && sv.f_blocks > 0) {
            unsigned long long blocks = sv.f_blocks;
            unsigned long long avail = sv.f_bavail;
            disk = (int)(100ULL * (blocks - avail) / blocks);
            dtGb = (long)((blocks * sv.f_frsize) / (1024ULL * 1024ULL * 1024ULL));
        }

        double load = readFileDouble("/proc/loadavg", 0);
        long up = (long)readFileDouble("/proc/uptime", 0);
        long nc = sysconf(_SC_NPROCESSORS_ONLN);
        if (nc < 1) nc = 1;

        // 带宽：本窗口平均速率，换算成 KB/s（整数，便于本机解析）
        long rxk = 0, txk = 0;
        if (rx1 >= rx0 && tx1 >= tx0) {
            rxk = (long)((rx1 - rx0) / 1024 / (unsigned long long)interval);
            txk = (long)((tx1 - tx0) / 1024 / (unsigned long long)interval);
        }

        printf("CPU=%d MEM=%d MT=%ld MU=%ld DISK=%d DT=%ld LOAD=%.2f RXKB=%ld TXKB=%ld UP=%ld NC=%ld\n",
               cpu, mem, mt, mu, disk, dtGb, load, rxk, txk, up, nc);
        fflush(stdout);

        t0 = t1;
        i0 = i1;
        rx0 = rx1;
        tx0 = tx1;
    }
    return 0;
}
