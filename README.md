<div align="center">

# Swarm Voice

**Говорите по-русски. Отправляйте запросы в Codex на английском.**

**[Скачать DMG · Download for Mac](https://github.com/alman002/swarm-voice/releases/latest)** · Apple silicon · macOS 27+

[Русский](#ru) · [English](#en) · [Параметры / Parameters](#parameters) · [MIT](LICENSE)

<img src="docs/idle.png" width="245" alt="Swarm Voice — микрофон и меню">
<img src="docs/recording.png" width="245" alt="Идёт запись — нажмите красный квадрат для остановки">
<img src="docs/recognizing.png" width="245" alt="Распознавание на этом Mac">

**Apple silicon** · **SwiftUI** · **Whisper Medium** · **Qwen3 4B**

</div>

<a id="ru"></a>

## Русский

Swarm Voice добавляет плавающую кнопку диктовки в настольное приложение ChatGPT с Codex. Нажмите микрофон, продиктуйте задачу и нажмите красный квадрат. Mac распознает речь, подготовит текст и по умолчанию отправит его в исходный чат. Можно оставить текст в поле для проверки или вставить русскую расшифровку без перевода.

| Вы говорите | В чат попадёт, например |
| --- | --- |
| «Так, давай, пожалуйста, проверь проект, запусти тесты и, самое главное, дизайн не меняй. Ответь по-русски». | Check the project and run the tests. Do not change the design. Reply in Russian. |

Краткий режим убирает повторы и слова-паразиты. Это может сократить число входных токенов. Экономия зависит от текста и токенизатора выбранной модели. Чтобы получить ответ по-русски, скажите об этом в конце запроса.

[Установка](#ru-install) · [Первый запуск](#ru-start) · [Режимы](#ru-modes) · [Если что-то не работает](#ru-help) · [Модели](#parameters)

<a id="ru-install"></a>

### Установка из DMG · без Терминала

1. На Mac с Apple silicon и macOS 27 или новее скачайте **Swarm-Voice-1.4.1-arm64.dmg** из [GitHub Releases](https://github.com/alman002/swarm-voice/releases/tag/v1.4.1). Движки уже внутри. Homebrew и инструменты разработчика для DMG не нужны.
2. Закройте предыдущую версию, откройте образ, перетащите **Swarm Voice** в **Applications** и извлеките образ. Если у вас уже есть копия в ~/Applications, запускайте только одну версию.
3. Откройте Swarm Voice из «Программ». Нажмите **Установить**. Модели займут 3,04 ГБ. Если они уже установлены, приложение пропустит этот шаг. После отмены откройте приложение снова, чтобы продолжить.
4. Перейдите к [настройке разрешений](#ru-start). Интерфейс приложения на русском языке.

> Сборка имеет локальную подпись без Developer ID и нотарификации Apple. macOS может заблокировать запуск. Если вы не доверяете файлу, не открывайте его. Ниже описана альтернативная сборка из исходников.

### 1. Что понадобится для сборки из исходников

| Компонент | Как проверить |
| --- | --- |
| Mac с Apple silicon и микрофоном | В меню  → «Об этом Mac» указан чип Apple серии M. Сборка рассчитана на arm64. |
| Настольный [Codex](https://openai.com/codex/) | Войдите в аккаунт и откройте чат. Поддерживается приложение с идентификатором `com.openai.codex`, которое может называться ChatGPT. Браузер и расширение IDE не поддерживаются. |
| Инструменты разработчика Apple | Целевая версия приложения — macOS 14+. Для сборки текущих исходников нужен SDK с API macOS 27.3. Проверенная конфигурация — macOS 27.3, SDK 27.3 и Swift 6.4.4. |
| [Homebrew](https://brew.sh/) | Программа ищет исполняемые файлы в `/opt/homebrew/bin`. |
| Интернет и место на диске | Для моделей нужно **3,04 ГБ** плюс место для инструментов и временных файлов. Распознавание и перевод работают локально. Для отправки в чат нужен интернет. |

### 2. Установка из исходников

Откройте **Терминал** через Spotlight (⌘ Space). Выполняйте блоки по порядку. При ошибке остановитесь и проверьте [подсказки](#ru-help).

**Установите инструменты Apple**, если их ещё нет. Дождитесь окончания установки в системном окне.

```sh
xcode-select --install
```

Установите Homebrew по [инструкции на brew.sh](https://brew.sh/) и выполните предложенные установщиком команды из раздела **Next steps**. Откройте новое окно Терминала и проверьте окружение.

```sh
uname -m
xcrun --show-sdk-version
brew --prefix
```

Ожидаются `arm64`, SDK 27.3 или новее и `/opt/homebrew`. Если SDK старее, обновите Command Line Tools через «Обновление ПО». Для нового SDK может понадобиться обновление macOS.

**Скачайте проект и установите движки.** Команды создадут папку `~/swarm-voice`. Оставьте это окно Терминала открытым.

```sh
cd ~
git clone https://github.com/alman002/swarm-voice.git
cd swarm-voice
brew install whisper.cpp llama.cpp
```

**Скачайте модели и соберите приложение.** Скрипт загрузит три файла с Hugging Face и проверит SHA-256 каждого. Если связь прервётся, повторите `./models.sh`. Время установки зависит от скорости соединения.

```sh
./models.sh && ./build.sh
```

**Установите и запустите.** После успешной сборки выполните команды ниже. В дальнейшем открывайте Swarm Voice из папки `~/Applications`. Терминал можно закрыть.

```sh
mkdir -p "$HOME/Applications"
ditto ".build/Swarm Voice.app" "$HOME/Applications/Swarm Voice.app"
open -g "$HOME/Applications/Swarm Voice.app"
```

<a id="ru-start"></a>

### 3. Первый запуск и разрешения

1. Откройте нужный чат в Codex. Появится панель Swarm Voice. Перетащите её за шесть точек слева. Меню также доступно через значок звуковой волны в строке меню macOS.
2. Выберите **••• → Разрешить вставку в ChatGPT…**. В открывшихся системных настройках разрешите Swarm Voice управлять ChatGPT. Если macOS предлагает выбор приложений, достаточно ChatGPT. Это разрешение нужно для чтения состояния поля, вставки и нажатия кнопки отправки.
3. Вернитесь в чат. **Нажмите внутри пустого поля рядом с подсказкой «Work with Codex»**, чтобы появился мигающий курсор. Обычно программа находит поле сама. Уберите вложения и сохраните имеющийся черновик отдельно.
4. Выберите **••• → Проверить поле ChatGPT…**. Когда приложение подтвердит, что нашло поле, закройте окно проверки и вернитесь к полю ввода.
5. Для пробной записи снимите галочку **Отправлять сразу**. На панели появится **Enter**. Нажмите бирюзовый микрофон и разрешите доступ к микрофону. Начинайте говорить, когда увидите таймер и красный квадрат.
6. Скажите «Объясни, что делает этот проект. Ответь по-русски». Нажмите красный квадрат. Оставайтесь в этом чате до конца обработки. Проверьте перевод и нажмите Enter, если хотите его отправить.

> **Автоотправка включена по умолчанию.** После пробной записи верните галочку **Отправлять сразу**. На панели появится **Авто**. Теперь достаточно нажать микрофон, сказать задачу и остановить запись. Если Codex уже выполняет задачу, сообщение может уточнить её через **Steer** или попасть в очередь через **Queue**.

**Черновики в бета-сборке.** Перед записью можно набрать часть сообщения. Swarm Voice допишет диктовку в конец черновика и, если включена автоотправка, отправит всё одним сообщением. Приложение добавит пробел, если черновик заканчивается непробельным символом. Если текст изменится до вставки, приложение остановит отправку и оставит черновик в поле. Черновики с вложениями блокируют автоматическую вставку и отправку. В DMG 1.4.1 перед записью требуется очистить поле.

<a id="ru-modes"></a>

### 4. Режимы и управление

| В меню **•••** | Результат |
| --- | --- |
| **Английский кратко** · по умолчанию | Qwen3 переводит и сокращает повторы. Подходит для разговорной диктовки. |
| **Английский дословно** | Qwen3 переводит без инструкции сокращать текст. Проверьте имена файлов, числа и отрицания. |
| **Русский без перевода** | Текст Whisper сразу поступает в поле. Qwen3 не запускается. |
| **Перевести файл TXT или MD…** | Полный перевод файла UTF-8 до 12 000 байт. В окне результата можно переключаться между оригиналом и переводом, копировать или сохранять текст. Автоотправка для файлов отключена. |

- **Пауза** не завершает запись. Красный квадрат останавливает её, а **×** отменяет запись или обработку.
- **Длинные запросы** лучше делить по смыслу. Для перевода доступны 12 000 байт исходного текста, контекст 8 192 токена и до 2 048 выходных токенов. Незавершённый перевод не отправляется.
- **Важные инструкции** сначала проверяйте в режиме Enter. Модели могут исказить запрет, число или путь к файлу. Режим и настройка отправки сохраняются между запусками.
- **Обновление** — выберите «Выйти из Swarm Voice», выполните `cd ~/swarm-voice`, затем `git pull --ff-only` и повторите шаги сборки, установки и запуска. Уже скачанные модели пройдут проверку повторно.

<a id="ru-help"></a>

### 5. Если что-то не работает

| Что произошло | Что сделать |
| --- | --- |
| Значок есть, панели нет | Активируйте окно Codex. В меню волны выберите **Вернуть кнопку на экран**. |
| Нет звука или доступа | В «Системных настройках → Конфиденциальность и безопасность» проверьте «Микрофон» и «Универсальный доступ». После пересборки может понадобиться заново добавить установленную копию Swarm Voice. |
| Не найдено поле или не подтверждён чат | Закройте всплывающие окна, нажмите внутри поля **Work with Codex** и запустите проверку поля. Не меняйте чат или приложение во время обработки. |
| Текст остался в поле | Проверьте, не ушло ли сообщение. Если это по-прежнему черновик, отправьте его один раз клавишей Enter. Если поле пустое, проверьте окно результата или **Скопировать последний текст** в меню до начала следующей записи. |
| Нет модели или движка | Из `~/swarm-voice` повторите `./models.sh`. Проверьте оба исполняемых файла по [инструкции ниже](#checks). |
| Ошибка сборки с `kAXTrustedCheckOptionTargetBundleIdentifier` | Проверьте версию SDK через `xcrun --show-sdk-version`. Минимальная версия запуска приложения и версия SDK для сборки различаются. |

**Конфиденциальность.** Swarm Voice обрабатывает звук и текст на Mac без ключа API. Временный каталог доступен владельцу (0700) и удаляется при штатном завершении обработки или отмене. После сбоя файлы могут остаться. При вставке приложение временно использует буфер обмена и восстанавливает его, если содержимое не изменилось. Менеджеры буфера могут сохранить копию. При отправке готовый текст получает ChatGPT или Codex.

---

<a id="en"></a>

## English

**Speak Russian. Send an English prompt to Codex.** Swarm Voice puts a small recording panel over the desktop chat. Click the microphone, speak, then click the red square. Your Mac transcribes the recording and prepares a message for the original chat. You can send it automatically, review the draft first, or keep the Russian transcript.

For example, «Проверь проект, запусти тесты и не меняй дизайн. Ответь по-русски» can become *Check the project and run the tests. Do not change the design. Reply in Russian.*

Compact mode removes filler and repetition. This can reduce input tokens, depending on the text and the target model’s tokenizer. To get a Russian reply, include that request in your dictation.

[Install](#en-install) · [First run](#en-start) · [Controls](#en-controls) · [Troubleshooting](#en-help) · [Models](#parameters)

<a id="en-install"></a>

### Install from the DMG · no Terminal required

1. On Apple silicon with macOS 27 or later, download **Swarm-Voice-1.4.1-arm64.dmg** from [GitHub Releases](https://github.com/alman002/swarm-voice/releases/tag/v1.4.1). Both engines are included. Homebrew and developer tools are unnecessary for the DMG.
2. Quit any previous version. Open the image, drag **Swarm Voice** to **Applications**, then eject the image. Run only one copy if you also have an older version in ~/Applications.
3. Open Swarm Voice from Applications. Click **Установить** (Install) to download the models (3.04 GB). Existing installations with all models skip this step. Reopen the app to resume after cancellation.
4. Continue to [permissions](#en-start). The app interface is in Russian.

> This build is ad hoc signed without Apple Developer ID or notarization. macOS may block it. If you do not trust the download, leave it closed. The source build instructions follow.

### 1. Source build requirements

- **Apple silicon Mac** with a microphone. The build targets arm64 and macOS 14 or later. Compiling this source requires an SDK that includes the macOS 27.3 Accessibility API. Tested on macOS 27.3 with SDK 27.3 and Swift 6.4.4.
- **[Codex desktop](https://openai.com/codex/)** signed in with a chat open. Swarm Voice targets the app with bundle ID `com.openai.codex`, which may appear as ChatGPT. Browser tabs and IDE extensions are unsupported.
- **[Homebrew](https://brew.sh/)** installed at `/opt/homebrew`. Swarm Voice uses absolute paths to the two command-line tools.
- **3.04 GB for the models**, plus space for developer tools and temporary files. Downloading dependencies and sending chat messages require internet access. Speech recognition and translation run locally.

### 2. Install from source

Open **Terminal** with Spotlight (⌘ Space). Run each block in order. Stop if a command fails and check [troubleshooting](#en-help).

**Install Apple Command Line Tools** if needed. Wait for the macOS installer to finish.

```sh
xcode-select --install
```

Follow the [Homebrew installation instructions](https://brew.sh/), including the installer’s **Next steps**. Open a new Terminal window and check the environment.

```sh
uname -m
xcrun --show-sdk-version
brew --prefix
```

Expect `arm64`, SDK 27.3 or newer, and `/opt/homebrew`. If your SDK is older, update Command Line Tools through Software Update. A newer SDK may require a macOS update.

**Get the source and install the inference tools.** Keep the same Terminal window open for the remaining steps.

```sh
cd ~
git clone https://github.com/alman002/swarm-voice.git
cd swarm-voice
brew install whisper.cpp llama.cpp
```

**Download the models and build.** The script fetches three files from Hugging Face and verifies each SHA-256 checksum. If the connection drops, rerun `./models.sh`. Download time depends on your connection.

```sh
./models.sh && ./build.sh
```

**Install and launch** after the build succeeds. You can now close Terminal. Launch Swarm Voice from `~/Applications` next time.

```sh
mkdir -p "$HOME/Applications"
ditto ".build/Swarm Voice.app" "$HOME/Applications/Swarm Voice.app"
open -g "$HOME/Applications/Swarm Voice.app"
```

<a id="en-start"></a>

### 3. First run and permissions

The interface is in Russian. The labels below match the app.

1. Bring your Codex chat to the front. Drag the floating panel by the six dots on the left. The waveform icon in the macOS menu bar opens the same menu.
2. Choose **••• → Разрешить вставку в ChatGPT…** (allow pasting). Grant Swarm Voice Accessibility access in System Settings. If macOS offers per-app access, select ChatGPT alone. Swarm Voice uses this permission to inspect the editor, paste text and press Send.
3. Return to the chat. **Click inside the empty message box next to “Work with Codex”** until you see the blinking caret. Swarm Voice usually finds the field automatically. Save any draft elsewhere and remove attachments first.
4. Choose **••• → Проверить поле ChatGPT…** (check the input). Once the app confirms it found the message field, close the check window and return to the editor.
5. For a trial run, uncheck **Отправлять сразу** (send immediately). The panel will show **Enter**. Click the mint microphone, grant microphone access and wait for the timer and red square.
6. Say «Объясни, что делает этот проект. Ответь по-русски». Click the red square. Keep the same chat active while processing finishes. Read the draft and press Enter if you want to send it.

> **Auto-send is on by default.** Re-enable **Отправлять сразу** after the trial. The panel will show **Авто**. From then on, click to record and click to stop. If Codex is busy, the message may steer the current task or enter the queue.

**Drafts in the beta build.** You can type part of your message before recording. Swarm Voice appends the dictation to your draft and sends the whole message if auto-send is enabled. It adds a space if the draft ends with a non-whitespace character. If the draft changes before pasting, the app stops delivery and leaves your draft in the editor. Attachments block automatic pasting and sending. The 1.4.1 DMG requires an empty field before recording.

<a id="en-controls"></a>

### 4. Modes and controls

| Menu label | Result |
| --- | --- |
| **Английский кратко** · default | Concise English. Qwen3 translates while removing filler and repeated phrases. |
| **Английский дословно** | English translation without a shortening instruction. Check filenames, numbers and negations. |
| **Русский без перевода** | The Russian Whisper transcript goes directly to the editor. Qwen3 is skipped. |
| **Перевести файл TXT или MD…** | Full translation of a UTF-8 text or Markdown file up to 12,000 bytes. Switch between the original and translation, copy or save the result. File translations are never sent automatically. |

- **Pauses** do not end a recording. The red square stops it. **×** cancels recording or processing.
- **Long requests** work best in sections. Translation accepts up to 12,000 source bytes, with an 8,192-token context and up to 2,048 generated tokens. Incomplete translations are withheld.
- **Review sensitive commands** in Enter mode. Models can misread a prohibition, number or path. Mode and delivery preferences persist between launches.
- **To update**, quit via **Выйти из Swarm Voice**, run `cd ~/swarm-voice` and `git pull --ff-only`, then repeat the model, build and install steps. Existing models are verified again.

<a id="en-help"></a>

### 5. Troubleshooting

| Symptom | What to do |
| --- | --- |
| Menu icon visible but no panel | Activate Codex. Select **Вернуть кнопку на экран** from the waveform menu to reset the panel position. |
| No audio or no access | Check Microphone and Accessibility under System Settings → Privacy & Security. After a rebuild, you may need to re-add the installed copy of Swarm Voice. |
| Editor missing or chat could not be confirmed | Close dialogs, click inside **Work with Codex**, then run the input check. Stay in the original chat and app until processing ends. |
| Text stayed in the editor | Check whether it was already sent. If it is still a draft, press Enter once. If the editor is empty, check the result window or **Скопировать последний текст** (copy last text) before recording again. |
| Missing model or executable | Rerun `./models.sh` from `~/swarm-voice`. Verify both binaries with the [checks below](#checks). |
| Compiler cannot find `kAXTrustedCheckOptionTargetBundleIdentifier` | Check `xcrun --show-sdk-version`. The build SDK requirement is newer than the deployment target. |

**Privacy.** Swarm Voice processes audio and text locally without an API key. It uses an owner-only temporary directory (0700) and removes it after normal processing or cancellation. A crash may leave files behind. Pasting temporarily uses the system clipboard and restores the previous contents if unchanged. Clipboard managers may retain a copy. Sending a message shares the final text with ChatGPT or Codex.

---

<a id="parameters"></a>

## Модели и параметры · Models and parameters

| Этап / Stage | Компонент / Component | Файл / File | Размер / Size |
| --- | --- | --- | ---: |
| Поиск речи / Voice activity detection | [Silero VAD 6.2.0](https://huggingface.co/ggml-org/whisper-vad) | `ggml-silero-v6.2.0.bin` | 0.89 MB |
| Речь → текст / Russian speech-to-text | [Whisper Medium Q5_0](https://huggingface.co/ggerganov/whisper.cpp) | `ggml-medium-q5_0.bin` | 539.21 MB |
| Перевод и сокращение / Translation and shortening | [Qwen3-4B-Instruct-2507 Q4_K_M](https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF) | `Qwen3-4B-Instruct-2507-Q4_K_M.gguf` | 2,497.28 MB |

**Каталог моделей / Model directory** · `~/Library/Application Support/Swarm Voice/Models`

[models.sh](models.sh) содержит ссылки для загрузки и контрольные суммы. Для сокращения используется та же Qwen3 с другой инструкцией. Отдельную модель для резюмирования скачивать не нужно.

[models.sh](models.sh) contains download URLs and checksums. Compact mode uses the same Qwen3 model with a different instruction. No separate summarization model is required.

<details>
<summary><strong>Запись и распознавание / Recording and transcription</strong></summary>

[Recorder.swift](Recorder.swift) · AVFoundation / AVAudioEngine → WAV, PCM Int16, 16 kHz, mono. Запрошенный буфер микрофона / requested input buffer ≈ 120 ms. Буфер конвертера / converter capacity: 8,192 frames.

[Engine.swift](Engine.swift) · [whisper.cpp](https://github.com/ggml-org/whisper.cpp) 1.9.6

```sh
whisper-cli -m "$WHISPER" -l ru -nt -np \
  --vad -vm "$SILERO" -vmsd 800 -vp 300 -sns -bs 2 -f "$WAV"
```

| Флаг / Flag | Значение / Meaning |
| --- | --- |
| `-m`, `-f`, `-l ru` | Модель, входной WAV, русский язык / Model, input WAV, Russian |
| `-nt -np` | Только текст без меток времени и служебных строк / Text without timestamps or diagnostic output |
| `--vad -vm` | Silero ищет речь после остановки записи / Silero detects speech after recording stops |
| `-vmsd 800` | Максимум 800 секунд на сегмент речи / Maximum speech segment of 800 seconds |
| `-vp 300` | Отступ вокруг речи 300 мс / 300 ms speech padding |
| `-sns -bs 2` | Подавление неречевых токенов, ширина луча 2 / Suppress non-speech tokens, beam size 2 |

</details>

<details>
<summary><strong>Перевод и сокращение / Translation and shortening</strong></summary>

[Engine.swift](Engine.swift) · [llama.cpp](https://github.com/ggml-org/llama.cpp) 1.2.0

```sh
llama-completion -m "$QWEN" -f "$PROMPT" -c 8192 -n 2048 \
  --no-conversation --no-escape --no-display-prompt --no-warmup \
  --no-context-shift --simple-io --temp 0 --no-perf
```

| Флаг / Flag | Значение / Meaning |
| --- | --- |
| `-m`, `-f` | Файл GGUF и временный текст запроса / GGUF model and temporary prompt file |
| `-c 8192 -n 2048 --temp 0` | Контекст, предел генерации и температура / Context size, generation limit and temperature |
| `--no-conversation --no-escape` | Один запрос, без обработки escape-последовательностей / Single completion with literal escape sequences |
| `--no-display-prompt --no-perf --simple-io` | Простой ввод-вывод без повтора запроса и статистики / Simple I/O without prompt echo or timing reports |
| `--no-warmup --no-context-shift` | Без прогрева модели и сдвига контекста / Skip warm-up and disable context shifting |

**Кратко / Compact**

> Translate Russian to concise English. Remove fillers and repetitions. Output just the English translation.

**Дословно / Full**

> Translate Russian to English, output only the translation.

Примеры команд показывают аргументы приложения. Переменные обозначают пути к файлам. Пользователю не нужно задавать их вручную. Приложение ожидает маркер завершения `[end of text]`.

The command examples document the app’s arguments. Variables stand for file paths supplied by the app. No shell configuration is needed for them. The app expects the completion marker `[end of text]`.

</details>

<details>
<summary><strong>Интерфейс и отправка / Interface and delivery</strong></summary>

| Файл / File | Назначение / Purpose |
| --- | --- |
| [main.swift](main.swift) · [Views.swift](Views.swift) | SwiftUI + AppKit. Панель, меню, разрешения, отмена и сохранение / Panel, menu, permissions, cancellation and saving |
| [Target.swift](Target.swift) | macOS Accessibility, NSPasteboard, CGEvent. Проверка чата и черновика, вставка, отправка / Chat and draft checks, paste and send |
| [build.sh](build.sh) · [Info.plist](Info.plist) | Swift 5 language mode, `-O`, `arm64-apple-macos14.0`, локальная подпись / ad hoc signing |

| Операция / Operation | Ожидание / Wait budget | Интервал / Poll interval |
| --- | ---: | ---: |
| Повторный поиск поля / Retry editor lookup | 450 ms | Один повтор / Once |
| Фокус / Focus | 1 s | 50 ms |
| Проверка вставки / Verify paste | 700 ms | 60 ms |
| Поиск кнопки / Find send button | 1.5 s | 60 ms |
| Проверка отправки / Verify submission | 2 s | 80 ms |

Программа проверяет окно, редактор, доступные данные чата и совпадение вставленного текста. У разных чатов могут совпадать заголовки. Очистка поля сама по себе не подтверждает получение сообщения сервером.

The app checks the window, editor, available chat identity and pasted text. Different chats can share a title. An empty editor alone does not confirm server receipt.

</details>

<a id="checks"></a>

### Проверка установки · Installation checks

```sh
cd ~/swarm-voice
/opt/homebrew/bin/whisper-cli --help
/opt/homebrew/bin/llama-completion --help
./models.sh
```

**Для разработчиков.** Для тестов дополнительно нужны FFmpeg и системный русский голос Milena. Если голос отсутствует, загрузите его в настройках озвучивания macOS. Тесты используют синтезированную речь, паузу в 21 секунду и тишину. Они проверяют режимы перевода и логику доставки без микрофона и отправки в чат.

**For developers.** The optional tests require FFmpeg and the macOS Russian voice Milena. Download it in macOS speech settings if missing. The suite uses synthetic speech, a 21-second pause and silence. It checks translation modes and delivery logic without recording the microphone or messaging a live chat.

```sh
brew install ffmpeg
say -v '?' | grep -i Milena
./test.sh
```

### Лицензия · License

[MIT © 2026 alman002](LICENSE). Лицензия распространяется на код Swarm Voice. Модели загружаются отдельно и имеют собственные условия использования.

The MIT license covers Swarm Voice code. Models are downloaded separately and remain subject to their respective terms.

### Сборка DMG · Packaging

Для сборки образа из исходников установите зависимости выше и Python 3, затем запустите `./release.sh`. Скрипт упаковывает локальные движки Homebrew вместе с их библиотеками и лицензиями. Минимальная версия macOS зависит от используемых бинарных файлов.

With the source dependencies and Python 3 installed, run `./release.sh`. The script bundles the local Homebrew engines, libraries and licenses. Check the minimum macOS version of your binaries before distributing a new build.
