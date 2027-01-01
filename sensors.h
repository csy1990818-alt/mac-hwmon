#ifndef SENSORS_H
#define SENSORS_H

int    sens_init(void);
double sens_cpu_temp(void);
double sens_cpu_load(void);
double sens_mem_used_gb(void);
double sens_mem_total_gb(void);
int    sens_fan_count(void);
double sens_fan_rpm(int idx);
int    sens_gpu_util(void);
double sens_gpu_mem_used_gb(void);
double sens_power_w(void);

/* 进程级内存排行（物理占用，不含 root）：调用 refresh 后按 idx 读 name/gb */
int    sens_mem_top_refresh(int limit);
const char *sens_mem_top_name(int idx);
double sens_mem_top_gb(int idx);
int    sens_mem_top_pid(int idx);
const char *sens_mem_top_path(int idx);



/* 网络速率（物理网卡 en*，字节/秒）：首次调用只建基线返回 0 */
int    sens_net_rate(double *rx_bps, double *tx_bps);

/* 进程级 CPU 排行（每秒差分，%）：refresh 后按 idx 读 */
int    sens_cpu_top_refresh(int limit);
void   sens_cpu_top_reset(void);
const char *sens_cpu_top_name(int idx);
double sens_cpu_top_pct(int idx);
int    sens_cpu_top_pid(int idx);
const char *sens_cpu_top_path(int idx);

#endif
