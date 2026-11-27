S1=$(awk '/^cpu /{t=0;for(i=2;i<=NF;i++)t+=$i;idle=$5+$6;print t" "idle}' /proc/stat)
sleep 0.6
S2=$(awk '/^cpu /{t=0;for(i=2;i<=NF;i++)t+=$i;idle=$5+$6;print t" "idle}' /proc/stat)
T1=${S1% *}; I1=${S1#* }
T2=${S2% *}; I2=${S2#* }
DT=$((T2-T1)); DI=$((I2-I1))
if [ "$DT" -gt 0 ]; then CPU=$((100*(DT-DI)/DT)); else CPU=0; fi
MP=$(awk '/^MemTotal/{t=$2} /^MemAvailable/{a=$2} END{printf "%d", 100*(t-a)/t}' /proc/meminfo)
MT=$(awk '/^MemTotal/{printf "%d",$2/1024}' /proc/meminfo)
MU=$(awk '/^MemTotal/{t=$2} /^MemAvailable/{a=$2} END{printf "%d",(t-a)/1024}' /proc/meminfo)
DP=$(df -m / | awk 'NR==2{printf "%d", 100*$3/($3+$4)}')
DT2=$(df -m / | awk 'NR==2{printf "%d", $2/1024}')
LOAD=$(cut -d' ' -f1 /proc/loadavg)
UP=$(cut -d. -f1 /proc/uptime)
NC=$(nproc)
echo "CPU=$CPU MEM=$MP MT=$MT MU=$MU DISK=$DP DT=$DT2 LOAD=$LOAD UP=$UP NC=$NC"
