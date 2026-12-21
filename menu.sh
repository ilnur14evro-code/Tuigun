#!/usr/bin/env bash
cd -- "$(dirname -- "$0")" || exit 1
n=2
period=8
trap 'echo' INT
while :; do
 printf '\033[2J\033[H'
 read -r rows cols < <(stty size 2>/dev/null) || { rows=16; cols=32; }
 if (( rows < 23 || cols < 35 )); then
 cat <<EOF
TUIGUN     0 Выход
1 Играть
2 Смотреть   3 +Qwen
4 Гибрид     5 +Qwen
6 Обучение   7 Проверка
8 Повтор     9 Классика
10 Скорость  11 Тест Qwen
12 Агенты: $n
13 Интервал Qwen: $period
14 Сброс обучения
Номер и Enter:
EOF
 else
 cat <<EOF
          T U I G U N
=================================
 1  Играть самому
 2  Наблюдать: модель без Qwen
 3  Наблюдать: модель + Qwen
 4  Карта и фоновые агенты
 5  Карта и фон + Qwen
 6  Обучение без карты
 7  Проверка навыков
 8  Повтор
 9  Классическое наблюдение
---------------------------------
10  Тест производительности
11  Проверить Qwen
12  Число фоновых агентов: $n
13  Интервал Qwen: $period
14  Сброс обучения
 0  Выход

Qwen советует, агент решает.
Номер и Enter:
EOF
 fi
 read -r k || break
 args=()
 case "$k" in
 0) break;;
 1) args=(play);;
 2) args=(watch --no-llm);;
 3) args=(watch --llm qwen --interval "$period");;
 4) args=(hybrid --agents "$n" --no-llm);;
 5) args=(hybrid --agents "$n" --llm qwen --interval "$period");;
 6|7)
 read -rp '1 без Qwen, 2 с Qwen, 0 назад: ' a
 case "$a" in 1) llm=off;; 2) llm=qwen;; *) continue;; esac
 if [[ $k == 6 ]]; then
 read -rp 'Шагов (0 до Ctrl+C): ' steps
 [[ $steps =~ ^[0-9]+$ ]] || continue
 args=(train --agents "$n" --steps "$steps")
 else
 read -rp 'Набор испытаний 1/2/3: ' suite
 [[ $suite =~ ^[123]$ ]] || continue
 args=(evaluate --suite "$suite")
 fi
 args+=(--llm "$llm" --interval "$period");;
 8) args=(replay);;
 9) args=(classic);;
 10) args=(benchmark);;
 11) args=(check-qwen);;
 12) read -rp 'Агенты: 1/2/3/4/8: ' a; [[ $a =~ ^[12348]$ ]] && n=$a; continue;;
 13) read -rp 'Интервал в шагах (1-9999): ' a; [[ $a =~ ^[1-9][0-9]{0,3}$ ]] && period=$a; continue;;
 14) read -rp 'Сброс обучения? RESET: ' a; [[ $a == RESET ]] || continue; args=(reset);;
 *) continue;;
 esac
 bash run.sh "${args[@]}"
 read -rp 'Enter: главное меню ' a || break
done
