-- Local, bilingual help. No network, books or account data required.
local M={}
local topics={
 {"start","Как пользоваться ReaderX","Using ReaderX",{
  {"Навигация","Navigation","Нажатие открывает раздел или меняет параметр. Стрелка влево возвращает на один уровень, × закрывает настройки. Листай страницы свайпом или стрелками внизу.","Tap to open a section or change a setting. Back returns one level; × closes settings. Swipe or use the footer arrows to change pages."},
  {"Подсказки","Hints","Кнопка ? вверху открывает справку текущего раздела. Удержание пункта показывает полное название, значение и пояснение без изменения настройки.","The ? button opens help for the current section. Hold a row to see its full title, value and explanation without changing it."},
  {"Где искать функции","Where to find features","Библиотека содержит умные полки, серии, OPDS и индекс. Синхронизация отвечает за позицию чтения. Обслуживание содержит обновления, архивы и диагностику.","Library contains smart shelves, series, OPDS and indexing. Synchronization handles reading position. Maintenance contains updates, backups and diagnostics."},
  {"Сохранение","Saving","Большинство настроек сохраняется сразу. Изменения стилей текста сначала видны в предпросмотре; выбери сохранение для книги или для всех книг.","Most settings save immediately. Text style changes first appear in preview; save for this book or all books."}}},
 {"library","Библиотека и индекс","Library and index",{
  {"Начало работы","Getting started","Выбери папку с книгами и обнови индекс. Открытие каталога не требует сети. Индексация извлекает метаданные; книги не перемещаются.","Choose a book folder and update the index. Opening the catalog requires no network. Indexing extracts metadata without moving books."},
  {"Каталог","Catalog","Список, карточка книги, плотность и алфавитный указатель настраиваются отдельно. Поиск и фильтры применяются к индексированным книгам.","List, book details, density and alphabet index are configured separately. Search and filters work on indexed books."},
  {"Обновление индекса","Updating the index","Обычное обновление учитывает новые и изменённые файлы. Полное пересканирование нужно при проблемах метаданных; на большой библиотеке оно занимает больше времени.","A normal update handles new and changed files. Full rescans are for metadata problems and take longer on large libraries."}}},
 {"shelves","Умные полки","Smart shelves",{
  {"Где открыть","Where to open","В главном каталоге LibraryX всегда есть «Умные полки». В настройках библиотеки можно вывести отдельные полки на главную, менять порядок и скрывать ненужные.","Smart shelves are always available on the LibraryX home screen. In library settings you can pin individual shelves, change their order and hide unused shelves."},
  {"Автоматические подборки","Automatic collections","Продолжить чтение — начатые книги; к прочтению — выбранное в избранном; прочитанные — статус завершения; недавно добавленные — последние 30 дней; следующие тома — по однозначной нумерации серии.","Continue reading: started books. To read: selected favorites. Finished: completion status. Recently added: last 30 days. Next volumes: unambiguous series numbering."},
  {"Своя полка","Custom shelf","Выставь фильтры и локальный поиск в LibraryX. Открой умные полки и нажми «Сохранить текущие фильтры как полку». Она хранит условия, а не копии книг; состав меняется вместе с индексом.","Set filters and local search in LibraryX. Open smart shelves and save current filters as a shelf. It stores conditions, not book copies; membership follows the index."},
  {"Пустая полка","Empty shelf","Обнови индекс и проверь статусы книг. Полки не ищут файлы по сети и не помечают книги прочитанными автоматически.","Update the index and check book statuses. Shelves do not search the network or mark books finished automatically."}}},
 {"network","Сетевая библиотека (OPDS)","Network library (OPDS)",{
  {"Что такое OPDS","What is OPDS","OPDS — каталог книг на удалённом сервере. LibraryX использует штатный клиент KOReader, а не сервер синхронизации CrossPoint.","OPDS is a remote book catalog. LibraryX uses KOReader's native client, not the CrossPoint synchronization server."},
  {"Добавить каталог","Add a catalog","Настройки библиотеки → Сетевая библиотека → Добавить каталог. Укажи адрес OPDS, название и, если нужны, логин и пароль. Они хранятся штатным клиентом.","Library settings → Network library → Add catalog. Enter the OPDS URL, name and credentials if required. The native client stores them."},
  {"Найти книгу","Find a book","Открой сетевой каталог и выбери сервер. Если сервер поддерживает поиск, открой его из меню каталога. Из локального поиска можно передать запрос в OPDS; результаты не смешиваются.","Open the network catalog and choose a server. If it supports search, use the catalog menu. Local search can pass its query to OPDS; results remain separate."},
  {"Загрузка","Downloads","Включи загрузки в папку LibraryX, чтобы скачанные книги попадали в библиотеку. После успешной загрузки обнови индекс через появившийся пункт на главной. Без сети локальные книги остаются доступны.","Enable downloads to the LibraryX folder. After a successful download use the new home-screen indexing item. Local books remain available offline."},
  {"Если OPDS недоступен","If OPDS is unavailable","Включи штатный плагин OPDS в управлении плагинами KOReader и перезапусти приложение. Настройка адреса сама по себе не запускает обмен позициями чтения.","Enable the native OPDS plugin in KOReader's plugin management and restart. Configuring a catalog does not trigger reading-position sync."}}},
 {"series","Серии и продолжение чтения","Series and next books",{
  {"Прогресс серии","Series progress","Прогресс берётся из локального индекса. Текущую серию можно открыть кнопкой быстрой панели или через настройки библиотеки во время чтения.","Progress comes from the local index. Open the current series from the quick panel or library settings while reading."},
  {"Следующий том","Next volume","Следующий том предлагается при надёжной нумерации и завершённой предыдущей книге. Предложение после явной отметки прочтения включается отдельно. Книга сама не откроется.","The next volume is suggested when numbering is reliable and the previous book is finished. Suggestions after an explicit finished mark are opt-in. Books never open automatically."},
  {"Пропуски","Gaps","Пропуск номера означает только возможный пробел в локальных метаданных. Дубликаты и неоднозначный порядок отключают автоматический выбор.","A missing number only suggests a gap in local metadata. Duplicates and ambiguous order disable automatic selection."}}},
 {"text","Оформление текста","Text appearance",{
  {"Типографика и стили","Typography and styles","Размер шрифта, интервалы и поля используют параметры KOReader. Стили глав и других элементов доступны в поддерживаемых FB2/EPUB.","Font size, spacing and margins use KOReader settings. Chapter and element styles are available in supported FB2/EPUB books."},
  {"Предпросмотр","Preview","Изменяй стиль, смотри страницу и сохраняй для этой книги или глобально. При выходе с несохранённым черновиком ReaderX предложит выбор.","Edit a style, preview the page and save for this book or globally. ReaderX asks what to do with an unsaved draft when exiting."},
  {"Профили оформления","Style profiles","Это только типографика и стили элементов, в отличие от комплексного режима чтения. Архив оформления не заменяет полный бэкап.","These are typography and element styles only, unlike whole-reading modes. A style archive is not a full backup."}}},
 {"layout","Интерфейс и колонтитулы","Reading layout and bars",{
  {"Конструктор","Composer","Включи собственную компоновку, затем выбери верхнюю или нижнюю строку, левую, центральную или правую зону. Добавляй и перемещай элементы; один тип не повторяется в одной строке.","Enable custom layout, then choose a bar and left, center or right group. Add and reorder items; each type can appear once in a bar."},
  {"Видимость","Visibility","Верхняя строка, нижняя строка и линейка скрываются независимо. Недоступные данные, например статистика времени чтения, не выдумываются и не выводятся.","Header, footer and ruler can be hidden independently. Unavailable data such as reading-time statistics is omitted."},
  {"Проверка","Preview","Посмотри страницу после изменения. Отступы влияют на место под текст. Отдельно настрой тап и удержание нижней панели.","Preview after changing the layout. Insets affect available text space. Footer tap and hold actions are configured separately."}}},
 {"controls","Зоны касания и быстрая панель","Tap zones and quick panel",{
  {"Зоны касания","Tap zones","Выбери область схемы 3×3, назначь действие и проверь касания. Размеры границ можно изменить без сброса назначений.","Select a region on the 3×3 diagram, assign an action and test taps. Change boundaries without resetting assignments."},
  {"Быстрая панель","Quick panel","Тап по ячейке открывает редактор кнопки. Настрой ряды, позицию и размеры; предпросмотр не выполняет выбранные команды.","Tap a cell to edit its button. Configure rows, placement and sizes; preview does not execute commands."},
  {"Дополнительные действия","Extra actions","В штатном KOReader создай профиль действий, затем назначь его одному из четырёх слотов ReaderX. Для управляемой цепочки выбери до шести поддерживаемых шагов. Сон, история и библиотека завершают цепочку.","Create an action profile in KOReader and assign it to one of four ReaderX slots. A controlled sequence supports up to six steps. Sleep, history and library terminate the sequence."}}},
 {"modes","Режимы чтения","Reading modes",{
  {"Комплексные профили","Whole-reading profiles","Режим может менять интерфейс, типографику, управление, подсветку и энергосбережение. При сохранении выбери нужные группы. Аппаратные и сетевые поля остаются локальными.","A mode can change layout, typography, controls, light and energy settings. Choose groups when saving. Hardware and network fields remain local."},
  {"Применение и отмена","Apply and undo","Перед применением сохрани или отмени черновик оформления. Предыдущий режим можно восстановить; типографика возвращается только в той же книге.","Save or discard the style draft first. Restore the previous mode if needed; typography can be undone only in the same book."},
  {"Перенос","Transfer","JSON-файл содержит переносимые режимы, а не учётные данные. Импорт добавляет новые имена, не перезаписывая существующие.","The JSON file contains portable modes, not credentials. Import adds new names without overwriting existing ones."}}},
 {"sync","Синхронизация и Wi-Fi","Sync and Wi-Fi",{
  {"Состояние и серверы","Status and servers","В состоянии видны подтверждённая отправка, получение, применение позиции, очередь и журнал. Серверы и разрешение конфликтов настраиваются в Deluxe-Sync.","Status shows acknowledged push, fetch, applied position, queue and history. Servers and conflict handling are configured in Deluxe-Sync."},
  {"Автоматический обмен","Automatic sync","Автосинхронизация документов и периодическая отправка — разные механизмы. Интервал 0 отключает только периодический таймер. Политика Wi-Fi определяет доступный режим подключения.","Document auto-sync and periodic push are different mechanisms. Interval 0 disables only the periodic timer. Wi-Fi policy controls available connection behavior."},
  {"Энергосбережение","Energy saving","Кнопка Wi-Fi → отправить → выключить выполняет обмен и выключает радио по возможности. На Android может понадобиться разрешённый ReaderX Wi-Fi Bridge. Без подтверждения отключения цепочка прекращается.","The Wi-Fi → push → off button syncs and turns radio off where supported. Android may require an authorized ReaderX Wi-Fi Bridge. A sequence stops without verified radio shutdown."},
  {"Идентификаторы","Identity","Имя читалки помогает узнать источник позиции, но не меняет ID. Совместимость FB2/FB2.ZIP включай на обоих устройствах после отключения автоматического обмена; сначала получи и проверь позицию.","Reader names identify the progress source without changing IDs. Enable FB2/FB2.ZIP matching on both devices after disabling automatic exchange; pull and review first."},
  {"Локальный возврат","Local rollback","Возврат использует сохранённую позицию до применения удалённой. Для FB2/EPUB — XPointer, для PDF — страница. Команда не отправляет позицию, но последующая автосинхронизация может отправить её.","Rollback restores a saved pre-apply location: XPointer for FB2/EPUB, page for PDF. It sends nothing itself, but later auto-sync may push the restored position."}}},
 {"maintenance","Резервные копии и обслуживание","Backups and maintenance",{
  {"Обновления","Updates","ReaderX Suite обновляется целиком: ReaderX, LibraryX и Deluxe-Sync. Проверяется архив. Компактная копия перед обновлением включена по умолчанию.","ReaderX Suite updates all three components together. The archive is verified. Compact pre-update backup is enabled by default."},
  {"Компактная копия","Compact backup","Сохраняет настройки, не книги, индекс, шрифты или код. Периодическое копирование включается отдельно и не будит устройство. Архив локальный и незашифрованный, может содержать пароли.","Saves settings, not books, index, fonts or code. Periodic backups are opt-in and do not wake the device. Local archives are unencrypted and may contain passwords."},
  {"Полный бэкап","Full backup","Сохраняет настройки, шрифты, плагины и данные чтения в пределах предусмотренного формата. Сами книги не включены. Перенос с другой читалки сохраняет локальную идентичность; точное восстановление может вернуть ID архива.","Saves settings, fonts, plugins and reading data within the supported format. Books are not included. Transfer preserves local identity; exact restore can restore archived IDs."},
  {"Диагностика","Diagnostics","Отчёт о версиях, возможностях устройства и состоянии обмена остаётся локально. Он не содержит путей книг, имён устройств, серверных адресов и токенов. Ничего не отправляется автоматически.","The report covers versions, device capabilities and sync state locally. It excludes book paths, device names, server URLs and tokens. Nothing uploads automatically."}}},
}
local by={}
for _,x in ipairs(topics) do by[x[1]]=x end
M.topics=topics
function M.topic(id) return by[id] or by.start end
local routes={
 root="start",about="start",help_hub="start",libraryx="library",library_settings="library",
 library_shelves="shelves",library_shelves_help="shelves",library_shelf="shelves",library_saved_shelf="shelves",library_network="network",library_series="series",
 text="text",chapter_break="text",margins="text",style="text",fonts="text",style_apply="text",close_draft="text",profiles="text",named="text",named_profile="text",archives="text",archive="text",
 layout="layout",bars="layout",bars_group="layout",spacing="layout",footer_actions="layout",
 zones="controls",quick="controls",action_extensions="controls",macro_detail="controls",action_group="controls",
 reading_modes="modes",reading_mode_new="modes",reading_mode_detail="modes",
 sync="sync",deluxe="sync",device_ids="sync",sync_status="sync",sync_history="sync",sync_rollback="sync",external="sync",
 maintenance="maintenance",compact_settings="maintenance",diagnostics="maintenance",compact_backups="maintenance",full_backup="maintenance",full_backups="maintenance",full_restore="maintenance",updates="maintenance",
}
function M.forRoute(route)
 return routes[route] or (route:match("^library_") and "library") or ((route:match("^zone_") or route:match("^quick_")) and "controls") or "start"
end
local hints={
 custom_bars={"Выключено — штатная компоновка ReaderX. При включении можно самостоятельно выбирать элементы каждой строки.","Off uses the original ReaderX layout. On lets you choose each bar's items."},
 library_shelves={"Полки используют индекс и статусы книг. Книги не копируются и не перемещаются.","Shelves use the index and reading statuses. No books are copied or moved."},
 shelf_home={"Выводит отдельные полки в каталог. Общий пункт «Умные полки» остаётся всегда.","Pins individual shelves. The Smart shelves entry always remains."},
 offer_next={"Предложение появляется после явной отметки прочтения, если следующая книга однозначно определена.","Shows a suggestion after explicit completion when the next book is unambiguous."},
 opds_root={"При открытии OPDS устанавливается штатная папка загрузки KOReader. Выключение не отменяет уже выбранную папку.","Opening OPDS sets KOReader's native download folder. Turning this off does not undo the existing folder choice."},
 scan_simple={"Упрощённое извлечение данных ускоряет сканирование, но полнота метаданных может отличаться.","Simplified metadata extraction speeds up scanning but may yield less complete metadata."},
 scan_on_open={"Проверяет библиотеку при открытии из файлового менеджера. Для большой библиотеки можно обновлять индекс вручную.","Checks the library on opening from the file manager. Large libraries can be updated manually."},
 hide_duplicates={"Скрывает повторяющиеся записи в списках; не удаляет файлы.","Hides duplicate entries in lists; does not delete files."},
 filter_list={"Объединяет фильтры в отдельный раздел либо показывает их в главном каталоге.","Groups filters in one section or displays them on the home screen."},
 auto={"Штатный обмен Deluxe-Sync. Периодическая отправка ReaderX настраивается отдельно.","Native Deluxe-Sync exchange. ReaderX periodic push is configured separately."},
 interval={"Отправляет только изменённую позицию при активном чтении. 0 отключает периодический таймер.","Pushes changed positions during active reading. 0 disables the periodic timer."},
 wifi_mode={"Политика периодической отправки, а не глобальная настройка Wi-Fi. Доступные варианты зависят от устройства.","Periodic-push policy, not the global Wi-Fi setting. Available options depend on device capabilities."},
 energy_mode={"Тихий режим подавляет уведомления, но конфликт позиции всё равно может потребовать выбора.","Silent mode suppresses notifications, but position conflicts may still require a decision."},
 before_update={"При ошибке создания включённой копии установка отменяется.","If an enabled pre-update backup fails, installation is cancelled."},
 compact_interval={"Интервал проверяется при активном чтении. Отдельного пробуждения нет.","The interval is checked during active reading, without waking the device."},
 compact_retention={"Удаляются только проверенные компактные копии сверх лимита. Полные архивы не затрагиваются.","Only verified compact backups above the limit are removed. Full archives are unaffected."},
 mode_undo={"Возвращает предыдущее состояние выбранных групп. Типографика привязана к книге.","Restores the previous state of selected groups. Typography is tied to the book."},
}
function M.hint(id,t)
 local x=hints[id]
 return x and t(x[1],x[2]) or nil
end
return M
