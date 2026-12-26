// 传感器采集层 —— 全部无需 root
// CPU 温度: IOHID PMU tdie*   风扇: SMC F*Ac    GPU: IORegistry PerformanceStatistics
#include "sensors.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <math.h>
#include <mach/mach.h>
#include <sys/sysctl.h>
#include <IOKit/IOKitLib.h>
#include <CoreFoundation/CoreFoundation.h>

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEvent *IOHIDEventRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef, CFStringRef);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef, int32_t, int32_t, int32_t);
extern double IOHIDEventGetFloatValue(IOHIDEventRef, int32_t);

/* ---------------- 温度 ---------------- */
static IOHIDEventSystemClientRef g_client = NULL;
static IOHIDServiceClientRef g_tdie[64];
static int g_ntdie = 0;

/* ---------------- SMC ---------------- */
typedef struct { char major, minor, build; char reserved[1]; unsigned short release; } SMCVers;
typedef struct { unsigned short version, length; unsigned int cpuPLimit, gpuPLimit, memPLimit; } SMCPLimit;
typedef struct { unsigned int dataSize, dataType; char dataAttributes; } SMCKeyInfo;
typedef struct {
    unsigned int key; SMCVers vers; SMCPLimit pLimit; SMCKeyInfo keyInfo;
    char result, status, data8; unsigned int data32; char bytes[32];
} SMCKeyData;

static io_connect_t g_smc = 0;
static int g_fan_count = 0;

static unsigned int fourcc(const char *s) {
    return ((unsigned int)(unsigned char)s[0] << 24) | ((unsigned int)(unsigned char)s[1] << 16) |
           ((unsigned int)(unsigned char)s[2] << 8) | (unsigned int)(unsigned char)s[3];
}

static int smc_call(int index, SMCKeyData *in, SMCKeyData *out) {
    size_t outSize = sizeof(SMCKeyData);
    return IOConnectCallStructMethod(g_smc, index, in, sizeof(SMCKeyData), out, &outSize);
}

static double smc_read(const char *key, int *ok) {
    SMCKeyData in, out;
    *ok = 0;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = fourcc(key); in.data8 = 9;  // READ_KEYINFO
    if (smc_call(2, &in, &out) != KERN_SUCCESS || out.result) return 0;
    unsigned int size = out.keyInfo.dataSize, type = out.keyInfo.dataType;
    if (!size || size > 32) return 0;

    SMCKeyData i2, o2;
    memset(&i2, 0, sizeof i2); memset(&o2, 0, sizeof o2);
    i2.key = in.key; i2.keyInfo.dataSize = size; i2.data8 = 5;  // READ_BYTES
    if (smc_call(2, &i2, &o2) != KERN_SUCCESS || o2.result) return 0;
    *ok = 1;

    unsigned char *b = (unsigned char *)o2.bytes;
    // Apple Silicon 上 "flt " 与 "tlf" 的数据都是主机字节序(小端)，直接按 float 取
    if (type == fourcc("flt ") || type == fourcc("tlf")) { float f; memcpy(&f, b, 4); return f; }
    if (type == fourcc("fpe2")) return (double)(((unsigned)b[0]<<8)|b[1]) / 4.0;
    if (type == fourcc("ui8 ")) return (double)b[0];
    if (type == fourcc("ui16")) return (double)(((unsigned)b[0]<<8)|b[1]);
    if (type == fourcc("sp78")) return (double)(((signed char)b[0]<<8)|b[1]) / 256.0;
    return 0;
}

/* ---------------- GPU ---------------- */
static io_object_t g_gpu = 0;

/* ---------------- CPU 占用 ---------------- */
static unsigned long long g_prev_user = 0, g_prev_sys = 0, g_prev_idle = 0, g_prev_nice = 0;

/* ---------------- 内存 ---------------- */
static double g_mem_total_gb = 0;

int sens_init(void) {
    /* 温度 */
    g_client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (g_client) {
        CFArrayRef arr = IOHIDEventSystemClientCopyServices(g_client);
        if (arr) {
            CFIndex n = CFArrayGetCount(arr);
            for (CFIndex i = 0; i < n && g_ntdie < 64; i++) {
                IOHIDServiceClientRef s = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(arr, i);
                CFTypeRef p = IOHIDServiceClientCopyProperty(s, CFSTR("Product"));
                if (p && CFGetTypeID(p) == CFStringGetTypeID()) {
                    char b[64] = {0};
                    CFStringGetCString((CFStringRef)p, b, sizeof b, kCFStringEncodingUTF8);
                    if (strncmp(b, "PMU tdie", 8) == 0) {
                        CFRetain(s);
                        g_tdie[g_ntdie++] = s;
                    }
                }
                if (p) CFRelease(p);
            }
            CFRelease(arr);
        }
    }

    /* 风扇 */
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (svc) {
        if (IOServiceOpen(svc, mach_task_self(), 0, &g_smc) == KERN_SUCCESS) {
            int ok = 0;
            g_fan_count = (int)smc_read("FNum", &ok);
            if (!ok || g_fan_count < 0 || g_fan_count > 8) g_fan_count = 1;
        }
        IOObjectRelease(svc);
    }

    /* GPU */
    CFMutableDictionaryRef m = IOServiceMatching("IOAccelerator");
    g_gpu = IOServiceGetMatchingService(kIOMainPortDefault, m);
    if (!g_gpu) {
        m = IOServiceMatching("AGXAccelerator");
        if (m) g_gpu = IOServiceGetMatchingService(kIOMainPortDefault, m);
    }

    /* 内存总量 */
    unsigned long long memsize = 0;
    size_t sz = sizeof memsize;
    if (sysctlbyname("hw.memsize", &memsize, &sz, NULL, 0) == 0)
        g_mem_total_gb = (double)memsize / 1073741824.0;

    return 0;
}

double sens_cpu_temp(void) {
    double mx = 0;
    for (int i = 0; i < g_ntdie; i++) {
        IOHIDEventRef ev = IOHIDServiceClientCopyEvent(g_tdie[i], 15, 0, 0);
        if (!ev) continue;
        double v = IOHIDEventGetFloatValue(ev, 15 << 16);
        CFRelease(ev);
        if (v > mx && v < 150.0) mx = v;
    }
    return mx;
}

int sens_fan_count(void) { return g_fan_count; }

double sens_fan_rpm(int idx) {
    if (!g_smc || idx < 0 || idx >= 8) return 0;
    char key[8];
    snprintf(key, sizeof key, "F%dAc", idx);
    int ok = 0;
    double v = smc_read(key, &ok);
    return ok ? v : 0;
}

int sens_gpu_util(void) {
    if (!g_gpu) return -1;
    CFTypeRef p = IORegistryEntryCreateCFProperty(g_gpu, CFSTR("PerformanceStatistics"),
                                                  kCFAllocatorDefault, 0);
    if (!p) return -1;
    int util = -1;
    if (CFGetTypeID(p) == CFDictionaryGetTypeID()) {
        CFTypeRef v = CFDictionaryGetValue((CFDictionaryRef)p, CFSTR("Device Utilization %"));
        if (v && CFGetTypeID(v) == CFNumberGetTypeID()) {
            int x = 0;
            CFNumberGetValue((CFNumberRef)v, kCFNumberIntType, &x);
            util = x;
        }
    }
    CFRelease(p);
    return util;
}

double sens_gpu_mem_used_gb(void) {
    if (!g_gpu) return 0;
    CFTypeRef p = IORegistryEntryCreateCFProperty(g_gpu, CFSTR("PerformanceStatistics"),
                                                  kCFAllocatorDefault, 0);
    if (!p) return 0;
    double gb = 0;
    if (CFGetTypeID(p) == CFDictionaryGetTypeID()) {
        CFTypeRef v = CFDictionaryGetValue((CFDictionaryRef)p, CFSTR("In use system memory"));
        if (v && CFGetTypeID(v) == CFNumberGetTypeID()) {
            long long x = 0;
            CFNumberGetValue((CFNumberRef)v, kCFNumberLongLongType, &x);
            gb = (double)x / 1073741824.0;
        }
    }
    CFRelease(p);
    return gb;
}

double sens_cpu_load(void) {
    host_cpu_load_info_data_t info;
    mach_msg_type_number_t cnt = HOST_CPU_LOAD_INFO_COUNT;
    if (host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, (host_info_t)&info, &cnt) != KERN_SUCCESS)
        return 0;
    unsigned long long u = info.cpu_ticks[CPU_STATE_USER];
    unsigned long long s = info.cpu_ticks[CPU_STATE_SYSTEM];
    unsigned long long i = info.cpu_ticks[CPU_STATE_IDLE];
    unsigned long long n = info.cpu_ticks[CPU_STATE_NICE];

    unsigned long long du = u - g_prev_user, ds = s - g_prev_sys;
    unsigned long long di = i - g_prev_idle, dn = n - g_prev_nice;
    g_prev_user = u; g_prev_sys = s; g_prev_idle = i; g_prev_nice = n;

    unsigned long long tot = du + ds + di + dn;
    if (!tot) return 0;
    return (double)(du + ds + dn) / (double)tot;
}

double sens_mem_used_gb(void) {
    vm_statistics64_data_t vm;
    mach_msg_type_number_t cnt = HOST_VM_INFO64_COUNT;
    if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vm, &cnt) != KERN_SUCCESS)
        return 0;
    /* 页大小必须运行时取：Apple Silicon 是 16384 字节，Intel Mac 才是 4096。
       这里写死 4096 会让内存已用直接少算 4 倍。 */
    vm_size_t pgsz = 0;
    if (host_page_size(mach_host_self(), &pgsz) != KERN_SUCCESS || pgsz == 0) pgsz = 16384;
    double page = (double)pgsz;
    double active = vm.active_count * page;
    double wired = vm.wire_count * page;
    double compressed = vm.compressor_page_count * page;
    return (active + wired + compressed) / 1073741824.0;
}

double sens_mem_total_gb(void) { return g_mem_total_gb; }

/* ---------------- 整机功耗 ---------------- */
/* 接电源：SMC PSTR（系统功耗），兜底 PDTR（DC 输入，含适配器损耗）。
   电池供电：PSTR 只覆盖部分电源轨，改取 PPBR（电池放电功率）。
   返回 -1 表示读不到（界面显示 --）。 */
static io_object_t g_bat = 0;
static int g_bat_checked = 0;

static int on_ac_power(void) {
    if (!g_bat_checked) {
        g_bat_checked = 1;
        g_bat = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"));
    }
    if (!g_bat) return 1;               /* 无电池（台式机）按接电源处理 */
    CFTypeRef v = IORegistryEntryCreateCFProperty(g_bat, CFSTR("ExternalConnected"),
                                                  kCFAllocatorDefault, 0);
    if (!v) return 1;
    int ac = (CFGetTypeID(v) == CFBooleanGetTypeID() && CFBooleanGetValue((CFBooleanRef)v)) ? 1 : 0;
    CFRelease(v);
    return ac;
}

double sens_power_w(void) {
    int ok = 0;
    if (on_ac_power()) {
        double p = smc_read("PSTR", &ok);
        if (ok && p > 0.05 && p < 500) return p;
        p = smc_read("PDTR", &ok);
        if (ok && p > 0.05 && p < 500) return p;
        return -1;
    }
    double p = smc_read("PPBR", &ok);
    if (ok && p > 0.05 && p < 500) return p;
    p = smc_read("PSTR", &ok);
    if (ok && p > 0.05 && p < 500) return p;
    return -1;
}

/* ---------------- 进程级内存排行 ---------------- */
/* 数据源：libproc 的 proc_listpids + proc_pid_rusage(RUSAGE_INFO_V4).ri_phys_footprint，
   与活动监视器「内存」列同源，普通用户即可读取（他人的/root 进程读不到会直接跳过）。
   只看当前用户能读到的进程，所以 Top 列表加起来会小于「统一内存已用」。 */
#include <libproc.h>
#include <sys/proc_info.h>

#define SENS_MEMTOP_MAX 12
static char   g_mt_name[SENS_MEMTOP_MAX][48];
static double g_mt_gb[SENS_MEMTOP_MAX];
static pid_t  g_mt_pid[SENS_MEMTOP_MAX];
static char   g_mt_path[SENS_MEMTOP_MAX][512];
static int    g_mt_n = 0;

typedef struct { double gb; pid_t pid; char name[48]; char path[512]; } memtop_row;

int sens_mem_top_refresh(int limit) {
    g_mt_n = 0;
    if (limit < 1) limit = 1;
    if (limit > SENS_MEMTOP_MAX) limit = SENS_MEMTOP_MAX;

    int bytes = proc_listpids(PROC_ALL_PIDS, 0, NULL, 0);
    if (bytes <= 0) return 0;
    int cap = bytes / (int)sizeof(pid_t) + 32;
    pid_t *pids = (pid_t *)malloc(sizeof(pid_t) * (size_t)cap);
    if (!pids) return 0;
    int got = proc_listpids(PROC_ALL_PIDS, 0, pids, (uint32_t)(cap * sizeof(pid_t)));
    int np = got / (int)sizeof(pid_t);
    if (np <= 0) { free(pids); return 0; }

    memtop_row *rows = (memtop_row *)malloc(sizeof(memtop_row) * (size_t)np);
    if (!rows) { free(pids); return 0; }
    int nr = 0;
    for (int i = 0; i < np && i < cap; i++) {
        pid_t p = pids[i];
        if (p <= 0) continue;
        struct rusage_info_v4 ri;
        memset(&ri, 0, sizeof ri);
        if (proc_pid_rusage(p, RUSAGE_INFO_V4, (rusage_info_t *)&ri) != 0) continue;
        double gb = (double)ri.ri_phys_footprint / 1073741824.0;
        if (gb < 0.005) continue;                    /* 5MB 以下不列 */
        char nm[48] = {0};
        if (proc_name(p, nm, sizeof nm) <= 0) snprintf(nm, sizeof nm, "pid %d", (int)p);
        /* 去掉控制字符，避免画的时候乱码 */
        for (char *q = nm; *q; q++) if ((unsigned char)*q < 0x20) *q = ' ';
        char pbuf[PROC_PIDPATHINFO_MAXSIZE];
        pbuf[0] = 0;
        proc_pidpath(p, pbuf, sizeof pbuf);
        rows[nr].gb = gb;
        rows[nr].pid = p;
        strlcpy(rows[nr].name, nm, sizeof rows[nr].name);
        strlcpy(rows[nr].path, pbuf, sizeof rows[nr].path);
        nr++;
    }
    /* 选最大的 limit 个（nr 几百，limit ≤ 12，直接反复取最大即可） */
    int out = 0;
    for (int k = 0; k < limit; k++) {
        int best = -1;
        for (int i = 0; i < nr; i++) if (rows[i].gb >= 0 && (best < 0 || rows[i].gb > rows[best].gb)) best = i;
        if (best < 0) break;
        g_mt_gb[out] = rows[best].gb;
        g_mt_pid[out] = rows[best].pid;
        strlcpy(g_mt_name[out], rows[best].name, sizeof g_mt_name[out]);
        strlcpy(g_mt_path[out], rows[best].path, sizeof g_mt_path[out]);
        rows[best].gb = -1;
        out++;
    }
    g_mt_n = out;
    free(rows);
    free(pids);
    return g_mt_n;
}

const char *sens_mem_top_name(int idx) {
    if (idx < 0 || idx >= g_mt_n) return NULL;
    return g_mt_name[idx];
}

double sens_mem_top_gb(int idx) {
    if (idx < 0 || idx >= g_mt_n) return 0;
    return g_mt_gb[idx];
}

int sens_mem_top_pid(int idx) {
    if (idx < 0 || idx >= g_mt_n) return -1;
    return (int)g_mt_pid[idx];
}

const char *sens_mem_top_path(int idx) {
    if (idx < 0 || idx >= g_mt_n) return NULL;
    return g_mt_path[idx];
}

/* ---------------- 网络速率（en* 物理网卡） ---------------- */
#include <net/if.h>
#include <net/route.h>
#include <time.h>

static uint64_t g_net_rx = 0, g_net_tx = 0;
static struct timespec g_net_ts = {0, 0};
static int g_net_ok = 0;

static int net_totals(uint64_t *rx, uint64_t *tx) {
    int mib[6] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
    size_t len = 0;
    if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0 || len == 0) return -1;
    char *buf = (char *)malloc(len);
    if (!buf) return -1;
    if (sysctl(mib, 6, buf, &len, NULL, 0) < 0) { free(buf); return -1; }
    uint64_t r = 0, t = 0;
    char *p = buf, *end = buf + len;
    while (p + (int)sizeof(struct if_msghdr) <= end) {
        struct if_msghdr *ifm = (struct if_msghdr *)p;
        if (ifm->ifm_msglen <= 0) break;
        if (ifm->ifm_type == RTM_IFINFO2) {
            struct if_msghdr2 *m2 = (struct if_msghdr2 *)ifm;
            char name[IFNAMSIZ] = {0};
            if (if_indextoname(m2->ifm_index, name) &&
                strncmp(name, "en", 2) == 0 && (m2->ifm_flags & IFF_UP)) {
                r += m2->ifm_data.ifi_ibytes;
                t += m2->ifm_data.ifi_obytes;
            }
        }
        p += ifm->ifm_msglen;
    }
    free(buf);
    *rx = r; *tx = t;
    return 0;
}

int sens_net_rate(double *rx_bps, double *tx_bps) {
    uint64_t r = 0, t = 0;
    if (net_totals(&r, &t) != 0) return 0;
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    if (!g_net_ok) {                     /* 第一次只记基线 */
        g_net_ok = 1; g_net_rx = r; g_net_tx = t; g_net_ts = now;
        return 0;
    }
    double dt = (double)(now.tv_sec - g_net_ts.tv_sec) + (double)(now.tv_nsec - g_net_ts.tv_nsec) / 1e9;
    if (dt < 0.2) return 0;
    double dr = (r >= g_net_rx) ? (double)(r - g_net_rx) : 0.0;   /* 防计数器回绕 */
    double db = (t >= g_net_tx) ? (double)(t - g_net_tx) : 0.0;
    *rx_bps = dr / dt;
    *tx_bps = db / dt;
    g_net_rx = r; g_net_tx = t; g_net_ts = now;
    return 1;
}
