/// Where the boards of `docs/phases/phase-10-cutaway/reference` put their texts: left edge, right edge, baseline and the
/// first words. Read from the pages of the boards, without the texts whose value differs in the samples of the tests.
enum BoardTexts {
    static let pages: [(name: String, category: String, tab: String, texts: String)] = [
        ("A-CPU", "cpu", "overview", """
            20 94.6 106 34
            138.5 331.8 100 Efficiency cores carry
            30 84.8 150 Efficiency
            130.9 158 150 52%
            176 247.8 150 Performance
            362.3 388 150 16%
            36 47.9 183 E1
            65 83 184 61
            105 118.4 183 E2
            134 152 184 58
            36 49.7 238 E3
            65 83 239 52
            105 118.8 238 E4
            134 152 239 49
            36 49.6 293 E5
            65 83 294 47
            105 118.8 293 E6
            134 152 294 45
            182 195.4 184 P7
            211.8 233.2 188 38
            255.4 269.7 184 P8
            285.2 306.6 188 24
            328.8 343.1 184 P9
            358.6 380 188 14
            211.8 233.2 270 10
            22 124.6 360 Efficiency core 1
            22 51.4 28.5 CPU
            51.4 79.1 414 Now
            146 177.5 414 Apps
            237.2 279.3 414 Details
            332.6 376.9 414 History
            26 183 463 Busiest apps, last min
            298.1 394 462 100% is one core
            26 96.9 575 1 minute ago
            368.7 394 575 Now
            72 110.7 602 Xcode
            117.7 191.3 602 14 processes
            353.3 394 603 182%
            72 161.1 631 WindowServer
            168.1 248.9 631 part of macOS
            362.3 394 632 46%
            72 107.4 660 Safari
            114.4 189.6 660 23 processes
            362.3 394 661 38%
            72 165.7 689.5 Everything else
            353.3 394 690 142%
            """),
        ("A-CPU.1", "cpu", "apps", """
            138.5 331.8 100 Efficiency cores carry
            22 51.4 28.5 CPU
            51.6 78.9 146 Now
            145.6 177.9 146 Apps
            237.2 279.3 146 Details
            332.6 376.9 146 History
            26 58.3 244 Apps
            170.5 196 243.5 CPU
            204.3 252 243.5 Memory
            267.2 293 243.5 GPU
            317.5 343 243.5 Disk
            357.9 394 243.5 Power
            56 94 281 Xcode
            157.6 193 280 182%
            210.6 249 280 6.2 GB
            271.5 290 280 0%
            357.7 391 280 4.1 W
            56 142.9 319 WindowServer
            165.5 193 318 46%
            210.6 249 318 0.9 GB
            271.5 290 318 7%
            350.2 391 318 0.20 W
            56 90.4 357 Safari
            165.5 193 356 38%
            210.6 249 356 3.1 GB
            271.5 290 356 3%
            307.8 340 356 1.6 M
            357.7 391 356 1.2 W
            56 88.3 395 Slack
            165.5 193 394 21%
            210.6 249 394 1.3 GB
            271.5 290 394 0%
            307.8 340 394 0.3 M
            350.2 391 394 0.62 W
            56 110 433 Spotlight
            165.5 193 432 12%
            210.6 249 432 0.3 GB
            271.5 290 432 0%
            311.3 340 432 18 M
            350.2 391 432 0.05 W
            56 92.3 471 Figma
            173.3 193 470 9%
            210.6 249 470 2.4 GB
            264 290 470 12%
            350.2 391 470 0.08 W
            56 97.8 509 Photos
            173.3 193 508 6%
            210.6 249 508 0.6 GB
            271.5 290 508 0%
            307.8 340 508 9.1 M
            350.2 391 508 0.02 W
            56 91.5 547 Music
            173.3 193 546 4%
            210.6 249 546 0.5 GB
            271.5 290 546 0%
            350.2 391 546 0.03 W
            28 356.1 596 Helpers are counted wi
            28 300.4 613 12 system processes ke
            """),
        ("A-CPU.2", "cpu", "detail", """
            138.5 331.8 100 Efficiency cores carry
            22 51.4 28.5 CPU
            51.6 78.9 146 Now
            146 177.5 146 Apps
            236.6 279.9 146 Details
            332.6 376.9 146 History
            26 130.4 195 What the work is
            40 68.7 233 Apps
            74.7 102 233 24%
            132 172.3 233 macOS
            178.3 204 233 10%
            234 254.1 233 Idle
            260.1 287.9 233 66%
            26 98.6 285 Waiting line
            347.1 394 284 12 cores
            26 60.5 336 1 min
            60.5 87.1 336 4.21
            107.1 143.6 336 5 min
            143.6 171.3 336 3.87
            233.7 262.6 336 3.40
            """),
        ("A-Memory", "memory", "overview", """
            20 144.4 106 23.4
            150.4 179.6 106 GB
            194.6 314.7 81 Pressure is normal.
            194.6 317.3 100 In use, out of 36 GB.
            43 71.7 250.5 Apps
            174.7 207.5 250.5 Wired
            174.7 216.3 265.5 3.9 GB
            306.3 376.9 250.5 Compressed
            306.3 347.1 265.5 3.7 GB
            43 112.1 294.5 Cached files
            174.7 199.3 294.5 Free
            174.7 216.6 309.5 4.5 GB
            306.3 344.8 309.5 36 GB
            22 76.8 28.5 Memory
            51.4 79.1 352 Now
            146 177.5 352 Apps
            237.2 279.3 352 Details
            332.6 376.9 352 History
            26 81.4 401 Pressure
            341.6 394 400 Last hour
            26 256.4 469 Normal now. Tight for
            26 122.4 522 What is filling it
            315.5 394 521 Apps, 15.8 GB
            37 72.4 579 Xcode
            37 103.1 603 6.2 GB
            187 219.1 579 Safari
            248.4 275 555 +0.8
            214 247.8 639 Figma
            214 255.8 655 2.4 GB
            334 364.1 554 Slack
            307 344.8 637 Others
            307 348.5 653 2.8 GB
            26 355.7 693 Safari grew by 0.8 GB
            """),
        ("A-Memory.2", "memory", "detail", """
            150.4 179.6 106 GB
            194.6 314.7 81 Pressure is normal.
            194.6 317.3 100 In use, out of 36 GB.
            22 76.8 28.5 Memory
            51.6 78.9 146 Now
            146 177.5 146 Apps
            236.6 279.9 146 Details
            332.6 376.9 146 History
            26 60.2 195 Swap
            321.1 394 194 0.6 of 2.0 GB
            56.9 108.1 235 Memory
            149 206.7 225 0 KB/s out
            187 258.6 244 12 KB/s back
            324.3 350.7 235 SSD
            26 152.7 301 How memory is held
            26 61.2 329 Wired
            352.1 394 329 3.9 GB
            26 101.8 357 Compressed
            352.1 394 357 3.7 GB
            26 103 385 Active pages
            343.9 394 385 14.2 GB
            26 112.5 413 Inactive pages
            343.9 394 413 13.6 GB
            """),
        ("A-GPU", "gpu", "overview", """
            20 94.6 106 22
            138.5 304.5 81 Light work, drawing 4.
            138.5 283.3 100 Below is the last minu
            295 322.9 146 Tiler
            281 347.2 162 sorts shapes
            367 393 155 8%
            295 352.4 202 Renderer
            281 331.7 218 fills pixels
            359.6 393 211 19%
            281 327 258 Display
            281 331.3 274 2 screens
            22 56.4 311 Power
            22 68.2 331 4.6 W
            129.4 200.3 311 Temperature
            258.3 303.9 311 Memory
            22 51.7 28.5 GPU
            51.4 79.1 378 Now
            146 177.5 378 Apps
            237.2 279.3 378 Details
            332.6 376.9 378 History
            26 121.7 427 Who is drawing
            328.9 394 426 Last minute
            61 98.2 471 Figma
            362.3 394 471.5 12%
            61 150.1 531 WindowServer
            371.3 394 531.5 7%
            61 96.4 591 Safari
            371.3 394 591.5 3%
            26 136.7 665 Graphics memory
            326.6 394 664 2.1 of 27 GB
            """),
        ("A-Temperature", "thermal", "overview", """
            161 186.2 92 CPU
            161 201 128.6 58°
            229 254.5 92 GPU
            229 263.6 128.9 51°
            122 166.8 164 Memory
            173.9 197 164.1 44°
            223 266.2 164 Storage
            274.9 298 164.1 41°
            173.3 215.2 215.5 Battery
            222.2 246.7 216.5 30°
            22 112.2 381 58°
            126.2 294.2 356 CPU, hottest of 20 sen
            126.2 363 375 Performance cluster 1.
            22 42.1 423 20°
            238.6 292 423 75° warm
            310.8 352.9 423 90° hot
            22 107.3 28.5 Temperature
            67.4 95.2 460 Now
            185.2 234.8 460 Sensors
            316.5 360.8 460 History
            26 143.6 509 What warmed it up
            245.9 394 508 Thermal pressure: nomi
            26 83.5 565 CPU heat
            369.5 394 565.5 58°
            54 92 605 Xcode
            353.3 394 606 182%
            54 140.9 635 WindowServer
            362.3 394 636 46%
            54 88.4 665 Safari
            362.3 394 666 38%
            148 210.5 691 30 min ago
            311.1 334 691 now
            """),
        ("A-Temperature.1", "thermal", "detail", """
            161 186.2 92 CPU
            161 201 128.6 58°
            229 254.5 92 GPU
            229 263.6 128.9 51°
            122 166.8 164 Memory
            173.9 197 164.1 44°
            223 266.2 164 Storage
            274.9 298 164.1 41°
            173.3 215.2 215.5 Battery
            222.2 246.7 216.5 30°
            22 112.2 381 58°
            126.2 294.2 356 CPU, hottest of 20 sen
            126.2 363 375 Performance cluster 1.
            22 42.1 423 20°
            238.6 292 423 75° warm
            310.8 352.9 423 90° hot
            22 107.3 28.5 Temperature
            67.7 94.9 460 Now
            184.6 235.4 460 Sensors
            316.5 360.8 460 History
            26 53.4 509 CPU
            339.5 394 508 9 sensors
            26 156.7 537 Performance cluster 1
            371.5 394 537 58°
            26 158.6 565 Performance cluster 2
            371.5 394 593 53°
            """),
        ("A-Fans", "fan", "overview", """
            20 181.7 106 2,490
            187.7 232.8 106 RPM
            247.8 359.1 81 Quiet, and normal
            247.8 318.2 100 at this heat.
            22 50.2 147 Loud
            22 127.9 194 You can hear them
            335.6 398 194 4,500 RPM
            22 52.8 241 Quiet
            335.6 398 241 3,000 RPM
            63.7 84.3 336 40°
            145.9 166.1 336 55°
            227.2 246.8 336 70°
            308.7 329.3 336 85°
            22 95.7 366 Now, at 58°:
            101.7 171.3 366 2,490 RPM
            364.3 398 366 Quiet
            22 53.3 28.5 Fans
            67.4 95.2 410 Now
            188.9 231 410 Details
            316.5 360.8 410 History
            99 141.6 457.5 Left fan
            99 153.1 480.5 2,310
            99 172.5 496.5 21% of range
            299 349 457.5 Right fan
            299 353.1 480.5 2,490
            299 374.4 496.5 25% of range
            26 153.1 551 Who makes the heat
            274.2 394 550 Processor power now
            72 110.7 594.5 Xcode
            354.4 394 595.5 4.1 W
            72 107.4 625 Safari
            354.4 394 625.5 1.2 W
            72 105.2 655 Slack
            345.5 394 655.5 0.62 W
            """),
        ("A-Network", "network", "overview", """
            41 76.3 65 Down
            19 116 110 12.4
            120.1 154.9 110 MB/s
            259.9 277.6 65 Up
            237.9 305.8 110 1.8
            309.9 344.7 110 MB/s
            20 62.5 148 20 MB/s
            22 76.9 272 5 min ago
            373.9 398 272 now
            108 164 318 Wi-Fi 88%
            275.9 307.1 318 14 ms
            21.8 74.2 350 This Mac
            181.7 238.3 350 Home-5G
            348.8 395.2 350 Internet
            22 78.6 28.5 Network
            67.4 95.2 402 Now
            174.9 245.1 402 Connection
            316.5 360.8 402 History
            26 118.2 451 Response time
            334.8 394 450 14 ms now
            26 364 523 Nothing lost in 5 minu
            26 130.6 576 Good enough for
            47 113.4 598 Video calls
            47 113 614 14 ms delay
            173 256.3 598 Online games
            173 238.9 614 nothing lost
            299 352.8 598 4K video
            299 372.9 614 21 MB/s seen
            247.3 394 671 8.2 GB down, 1.1 GB up
            26 87.7 699 Local IPv4
            281.3 367 699 192.168.1.24
            """),
        ("A-Network.1", "network", "detail", """
            41 76.3 65 Down
            19 116 110 12.4
            120.1 154.9 110 MB/s
            259.9 277.6 65 Up
            237.9 305.8 110 1.8
            309.9 344.7 110 MB/s
            22 78.6 28.5 Network
            67.7 94.9 154 Now
            174.1 245.8 154 Connection
            316.5 360.8 154 History
            26 99.6 203 Wi-Fi signal
            26 68 231 Quality
            303.1 394 231 88%, excellent
            26 77.8 259 Strength
            338 394 259 −52 dBm
            26 60 287 Noise
            338 394 287 −94 dBm
            26 113.5 315 Signal to noise
            357.6 394 315 42 dB
            26 90.9 343 Link speed
            319.7 394 343 1,201 Mbps
            26 114.1 655 AirDrop, awdl0
            371.8 394 655 Idle
            """),
        ("A-Disk", "disk", "overview", """
            20 131.9 106 334
            137.9 209.5 106 GB free
            224.5 352.4 81 Drive health is good.
            224.5 366.7 100 62% of 994 GB is used.
            34 127.6 155 Macintosh HD
            34 63 216 Used
            34 90.4 236 612 GB
            231.3 256 216 Free
            196.4 256 236 334 GB
            304 384.6 163 Samsung T7
            304 328.7 216 Free
            304 361.1 236 180 GB
            22 135.3 282 Reading, 1,240 IOPS
            22 53.4 306 84
            53.4 82.5 306 MB/s
            219 316.8 282 Writing, 310 IOPS
            219 248.6 306 22
            22 51.2 28.5 Disk
            54 195.9 362 Samsung T7 is 91% full
            243.4 270.3 361.5 Hide
            300.3 386 361.5 Show in Finder
            41.7 69.5 410 Now
            117 148.6 410 Apps
            183.8 236.2 410 Volumes
            267.2 307.2 410 Health
            342.2 386.5 410 History
            26 170.5 459 Who is using it, in MB
            308.3 336.5 458 Read
            57 95.7 496 Xcode
            351 366.3 488.5 52
            57 112.6 534 Spotlight
            215 230.3 526.5 16
            57 99.8 572 Photos
            160 179 578.5 1.1
            57 101.1 610 macOS
            192 211 616.5 9.9
            26 205.9 677 Purgeable, macOS can c
            356 394 677 48 GB
            """),
        ("A-Disk.3", "disk", "health", """
            137.9 209.5 106 GB free
            224.5 352.4 81 Drive health is good.
            224.5 366.7 100 62% of 994 GB is used.
            22 51.2 28.5 Disk
            54 195.9 148 Samsung T7 is 91% full
            243.4 270.3 147.5 Hide
            300.3 386 147.5 Show in Finder
            42 69.2 196 Now
            117 148.6 196 Apps
            183.8 236.2 196 Volumes
            266.6 307.7 196 Health
            342.2 386.5 196 History
            26 94.8 245 SSD health
            26 83.6 273 Condition
            361.1 394 273 Good
            26 56.9 301 Wear
            340.2 394 301 3% used
            26 98.9 329 Data written
            345.3 394 329 41.2 TB
            26 96.3 357 Powered on
            337.2 394 357 412 days
            26 102 385 Temperature
            371.5 394 385 41°
            26 73.6 443 Activity
            26 62.9 471 Reads
            298.5 394 471 1,240 a second
            26 64.3 499 Writes
            310.7 394 499 310 a second
            """),
        ("A-Battery", "power", "overview", """
            20 144.4 106 14.2
            191.5 340.5 81 What your Mac is using
            70 139.3 147 No charger
            298 354.1 147 This Mac
            163.8 312 220 14.2 W from the batter
            36 114 336 78%
            359.7 378 280 left
            160.2 219.7 372 Now, 78%
            22 71.4 28.5 Battery
            41.7 69.5 407 Now
            108.1 157.5 407 Charger
            194.2 225.8 407 Apps
            267.2 307.2 407 Health
            342.2 386.5 407 History
            26 166.1 456 Where the power goes
            327.2 394 455 14.2 W in all
            40 64.8 494 CPU
            70.8 104.6 494 6.3 W
            134.6 159.8 494 GPU
            165.8 199.8 494 4.6 W
            229.8 339 494 Screen and the rest
            345 378.6 494 3.3 W
            26 215.7 546 What quitting an app b
            57 95.7 575.5 Xcode
            263 300 575.5 4.1 W
            327.5 378.5 575 +2 h 1 m
            57 92.4 606.5 Safari
            263 300 606.5 1.2 W
            57 90.2 637.5 Slack
            263 300 637.5 0.6 W
            26 126.4 701 Keeping it awake
            357.7 394 701 Music
            """),
        ("A-Battery.1", "power", "charger", """
            191.5 340.5 81 What your Mac is using
            22 71.4 28.5 Battery
            42 69.2 146 Now
            107.5 158.1 146 Charger
            194.2 225.8 146 Apps
            267.2 307.2 146 Health
            342.2 386.5 146 History
            26 165 195 No charger connected
            26 388.9 218 Plug one in to see how
            26 234.7 237 Plug one in to see how
            26 104.6 291 Last charger
            26 74.1 319 Charger
            313.9 394 319 70 W, USB-C
            26 65 347 Added
            293.7 394 347 38% in 2 h 48 m
            26 112.5 375 Highest power
            26 121.2 433 Other batteries
            26 105.8 461 Magic Mouse
            365.2 394 461 64%
            365.2 394 489 82%
            """),
        ("A-Battery.3", "power", "health", """
            191.5 340.5 81 What your Mac is using
            22 71.4 28.5 Battery
            42 69.2 146 Now
            108.1 157.5 146 Charger
            194.2 225.8 146 Apps
            266.6 307.7 146 Health
            342.2 386.5 146 History
            26 67.1 195 Health
            26 96 236 91%
            235.8 389.8 279 Service advised below
            26 91.8 304 Full charge
            269.9 394 304 7,884 of 8,660 mAh
            26 66 332 Cycles
            313.4 394 332 187 of 1,000
            26 88.2 390 Right now
            26 71.2 418 Voltage
            345 394 418 11.54 V
            26 71.4 446 Current
            310.1 394 446 1,230 mA out
            26 102 474 Temperature
            371.5 394 474 30°
            """),
        ("Main", "overview", "overview", """
            62.3 85.7 125 RPM
            327.7 364.2 113 2,490
            334.3 357.7 125 RPM
            140 188.1 81 Network
            140 232.7 106 ↓ 12.4  ↑ 1.8
            232.7 259.1 106 MB/s
            140 165.2 148 CPU
            175.3 208 148 Xcode
            140 197.8 177 34%
            237 262.5 148 GPU
            237 279.8 172 22%
            237 267.2 188 4.6 W
            38 84.6 195 Memory
            38 81.5 242.8 23.4
            38 83.9 258 of 36 GB
            140 214.8 254 Hottest, CPU
            253.9 280 254 58°
            309 333.8 195 Disk
            309 348.5 242.8 334
            309 348 258 GB free
            64 185 305 Battery, using 14.2 W
            64 134 407 78%
            22 84.5 28.5 Overview
            22 128.2 470 All running well.
            244 327.8 470 is nearly full.
            26 139.6 513 Who is using what
            162.6 187.4 512.5 CPU
            201.2 246.8 512.5 Memory
            260.4 285.6 512.5 GPU
            309.9 334.1 512.5 Disk
            353.8 388.2 512.5 Power
            54 92.7 542.5 Xcode
            158.7 191.3 541.5 182%
            205.6 242.4 541.5 6.2 GB
            304.7 339.3 541.5 61 MB
            355 387 541.5 4.1 W
            54 89.4 571.5 Safari
            162.6 187.3 570.5 38%
            205.6 242.4 570.5 3.1 GB
            264.2 281.8 570.5 3%
            303.2 340.8 570.5 1.6 MB
            355.3 386.7 570.5 1.2 W
            54 91.2 600.5 Figma
            166.2 183.8 599.5 9%
            205.9 242.1 599.5 2.4 GB
            260.3 285.7 599.5 12%
            351.8 390.2 599.5 0.08 W
            54 87.2 629.5 Slack
            162.6 187.3 628.5 21%
            205.9 242.1 628.5 1.3 GB
            303.2 340.8 628.5 0.3 MB
            351.8 390.2 628.5 0.62 W
            54 143.1 658.5 WindowServer
            162.6 187.3 657.5 46%
            205.9 242.1 657.5 0.9 GB
            263.9 282.1 657.5 7%
            351.8 390.2 657.5 0.20 W
            """),
    ]
}
