# Подача RetroArch в community-scripts.org

## Файлы (готовы к PR)
```
ct/retroarch.sh              — внутренний установщик (их фреймворк: variables/build_container/update_script)
install/retroarch-install.sh — хост-обёртка (качает ct/retroarch.sh)
frontend-retroarch.json      — запись для frontend.json сайта (вставить в массив)
```

## Пошаговая подача (GitHub flow)
1. **Fork**: открой https://github.com/community-scripts/ProxmoxVE → кнопка **Fork** → появится у тебя `Aleks1688/ProxmoxVE`.
2. **Клон своего форка**:
   ```bash
   git clone https://github.com/Aleks1688/ProxmoxVE.git
   cd ProxmoxVE
   git checkout -b add-retroarch
   ```
3. **Добавить файлы** из этой папки:
   - `ct/retroarch.sh`
   - `install/retroarch-install.sh`
   - в `frontend.json` — добавить объект из `frontend-retroarch.json` в массив `apps`.
4. **Логотип** (по желанию): PNG 512×512 в `public/third-party/logos/retroarch.png`.
5. **Проверить** локально на чистом Proxmox (их CI это же делает):
   - `bash -n ct/retroarch.sh`
   - прогнать установщик, убедиться что контейнер поднимается.
6. **Запушить + PR**:
   ```bash
   git add ct/retroarch.sh install/retroarch-install.sh frontend.json
   git commit -m "Add RetroArch (LXC, Sunshine/Moonlight, iGPU)"
   git push origin add-retroarch
   ```
   На GitHub откроется кнопка **Compare & pull request** → создать PR в upstream.
7. **Ревью**: мейнтейнеры проверят, CI прогонит. Правки по их комментариям → коммит в ту же ветку (PR обновится сам).

## Требования мейнтейнеров (важно)
- Никаких личных IP/паролей/хостов — всё параметризовано (var_*, whiptail).
- `var_gpu`/`var_unprivileged` корректны; у нас privileged=0 (нужен /dev/dri + uinput + uhid + input).
- `update_script()` обязателен (апгрейд).
- Ресурсы разумные (4 CPU / 4GB / 32GB).
- Читаемый код, их функции (`msg_info/msg_ok`, `$STD`, `fetch_to_tmp`, `get_latest_github_release`).
- ROM-файлы НЕ бандлить (авторские права) — только путь для host-bind.

## Замечание
Прототип проверен на домашнем Proxmox (RA 1.21 + PSX/N64/DC работают, iGPU VAAPI). Перед PR стоит прогнать установщик на чистом Proxmox один раз, чтобы CI прошёл с первого раза.