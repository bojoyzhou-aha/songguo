sg-smoke.mp4 是为本工程生成的 12 秒无声图案，640 × 360，H.264，24 fps，供调试首帧与退出。
重建命令
ffmpeg -f lavfi -i testsrc2=size=640x360:rate=24:duration=12 -an -c:v libx264 -crf 27 -pix_fmt yuv420p -movflags +faststart -threads 3 sg-smoke.mp4

可加有权使用的无隐私 MP4 或 MKV 短片。其他文件默认被 Git 忽略，但 Flutter 仍会打包本目录，禁止放入私人内容。
正式发布时移除此调试入口和样片资源声明。
