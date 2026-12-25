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

#endif
