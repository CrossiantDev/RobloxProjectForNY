# Обходчик · Анимации для «Дома»

[Общий ролик, 22,57 с](Linekeeper66.mp4) · [Blender Actions](Linekeeper_Motion.blend) · [GLB](Linekeeper_Motion.glb) · [FBX по одному клипу](fbx/)

Плейс `101400960448860` сохранён в Edit, версия 317. Шесть KeyframeSequence в `ServerStorage.Assets.Linekeeper66Animations` относятся к `ServerStorage.Assets.MonsterRig.Linekeeper66`. Они не опубликованы как Roblox Animation ID. Активный шаблон CabinMonster, скрипты и UI не изменены.

| Движение | Секунды | Приоритет | События в отсчётах от нуля при 30 кадрах/с |
|---|---:|---|---|
| [Walk](preview/Walk.mp4) | 0,80 ↻ | Movement | LeftStep 0, RightStep 12 |
| [Run](preview/Run.mp4) | 0,60 ↻ | Movement | LeftStep 0, RightStep 9 |
| [Stunned](preview/Stunned.mp4) | 2,00 ↻ | Action3 | Recoil 4, Slump 27, Recover 52 |
| [BreakWindow](preview/BreakWindow.mp4) | 0,80 | Action2 | Brace 5, BoardBreak 10, PullFree 15 |
| [CrawlWindow](preview/CrawlWindow.mp4) | 2,00 | Action3 | GripSill 9, HeadThrough 23, HipsThrough 35, ClearSill 48, Land 51, Inside 60 |
| [Kill](preview/Kill.mp4) | 1,80 | Action4 | Grab 8, Kill 10, Release 29, Recover 44 |

## При подключении

- Walk и Run идут на месте. При воспроизведении 1× скорость модели составляет 9,5 и 13,5 studs/с соответственно. При иной скорости меняйте темп пропорционально. Первые три клипа зациклены. Последний ключ каждого цикла повторяет первый. В Blender первый ключ на кадре 1.
- Для BreakWindow центр доски находится в 4,5 studs впереди, на высоте 7,2 studs над снегом. Момент разрушения соответствует BoardBreak. Рама, обломки и камера от первого лица присутствуют только в демонстрационном видео.
- CrawlWindow начинается снаружи у OutsidePoint, копыта на снегу. Разверните модель к InsidePoint. Кость Root уже переносит персонажа вперёд на 8 studs и вверх на 1 stud. Пока играет клип, pivot остаётся снаружи. На выходе синхронно перенесите pivot к полу внутри и сбросьте смещение Root. Одновременная интерполяция pivot по всему пути удвоит перемещение. Коллизия модели сама за костью не перемещается.
- Kill представляет один захват. Мгновенный исход определяется игровой логикой при контакте. Маркер Kill через 0,333 с нужен для визуального акцента и звука. Отдельной атаки, анимации жертвы и задержки урона в комплекте нет.
- JSON с именем клипа содержит локальные кватернионы XYZW. Для Root и таза перед ними стоит XYZ. Переносы уже поделены на GetScale() модели, около 3,57143. Animator применяет этот масштаб при воспроизведении. При прямой записи в Bone.Transform масштаб нужно вернуть.

## Проверки

[Замеры Animator в Edit](studio-playback.json) · [Проверка геометрии и контрольные позы](checks.json)

При проверке через Animator на временной копии замерена 231 позиция головы, таза, кистей, стоп и фонаря. Максимальное расхождение с расчётом в Blender менее 0,0016 stud. Проверка вершин относительно упрощённых объёмов рамы и выступов подоконника на 61 кадре CrawlWindow не выявила перекрытий глубже 0,001 stud. Межкадровые положения, работа ИИ, сетевой режим и устройства игроков в этом этапе не проверялись. Повторный импорт шести FBX подтвердил длины и число костей.

## Повторная сборка

Запускайте Blender в фоновом режиме. Скрипт author.py использует исходник ../Linekeeper66.blend и studio-rest.json. Он перезапишет результаты генерации в этой папке. Сохраните ручные правки отдельных Actions отдельно. Для превью использованы Blender 5.3, OptiX, Python и FFmpeg с drawtext. Из каталога проекта при наличии blender в PATH выполните

```powershell
blender -b assets/linekeeper/Linekeeper66.blend -P assets/linekeeper/motion/author.py
blender -b assets/linekeeper/motion/Linekeeper_Motion.blend -P assets/linekeeper/motion/render.py -- --all
blender -b assets/linekeeper/motion/Linekeeper_Motion.blend -P assets/linekeeper/motion/render.py -- Kill --eyes
python assets/linekeeper/motion/edit.py
```
