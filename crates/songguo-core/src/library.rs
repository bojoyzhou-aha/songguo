use regex::Regex;
use std::sync::LazyLock;

#[derive(Debug, PartialEq)]
pub struct Label {
    pub title: String,
    pub year: String,
    pub season: u16,
    pub episode: u16,
    pub edition: String,
}

static PART: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
    r"(?i)(?:S(\d{1,3})[ ._-]*)?E(?:P)?(\d{1,4})(?:\b|[_.])|(?:第(\d{1,3})季[ ._-]*)?第(\d{1,4})集"
).unwrap()
});
static YEAR: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"(?:^|[ ._（(\[-])((?:19|20)[0-9]{2})(?:$|[ ._）)\]-])").unwrap());
static EDITION: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
    r"(?i)2160p|1080[pi]|720p|480p|4k|8k|UHD|HDR10\+?|HDR|Dolby[ ._-]?Vision|WEB[ ._-]?DL|Remux|Blu[ ._-]?Ray|[xh]\.?26[45]|HEVC|导演剪辑版?|加长版|院线版|修复版|Director.s[ ._-]?Cut|Extended"
).unwrap()
});
static SEP: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"[ ._\[\]（）()]+").unwrap());

pub fn describe(name: &str) -> Label {
    let stem = name.rsplit_once('.').map_or(name, |(stem, _)| stem);
    let part = PART.captures(stem);
    let number = |a, b| {
        part.as_ref()
            .and_then(|c| c.get(a).or_else(|| c.get(b)))
            .and_then(|m| m.as_str().parse().ok())
            .unwrap_or(0)
    };
    let episode = number(2, 4);
    let season = if episode == 0 {
        0
    } else if part
        .as_ref()
        .is_some_and(|c| c.get(1).or_else(|| c.get(3)).is_some())
    {
        number(1, 3)
    } else {
        1
    };
    let year = YEAR
        .captures(stem)
        .filter(|c| c.get(1).unwrap().start() > 0);
    let first = [
        part.as_ref().and_then(|c| c.get(0)),
        year.as_ref().and_then(|c| c.get(1)),
        EDITION.find(stem),
    ]
    .into_iter()
    .flatten()
    .map(|m| m.start())
    .filter(|&p| p > 0)
    .min()
    .unwrap_or(stem.len());
    let title = SEP.replace_all(&stem[..first], " ");
    let title = title.trim_matches([' ', '-', '·']);
    let edition = EDITION
        .find_iter(stem)
        .map(|m| m.as_str())
        .collect::<Vec<_>>()
        .join(" ");
    Label {
        title: if title.is_empty() { stem } else { title }.to_owned(),
        year: year.map(|c| c[1].to_string()).unwrap_or_default(),
        season,
        episode,
        edition,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn seasons_and_versions_are_independent() {
        let a = describe("海岸来信 (2024) S02E03.2160p.导演剪辑版.mkv");
        assert_eq!(a.title, "海岸来信");
        assert_eq!(a.year, "2024");
        assert_eq!((a.season, a.episode), (2, 3));
        assert_eq!(a.edition, "2160p 导演剪辑版");
        let b = describe("海岸来信.第2季第03集.1080p.mp4");
        assert_eq!((b.title, b.season, b.episode), (a.title, 2, 3));
        assert_eq!(describe("海岸来信第二部.mp4").episode, 0);
        assert_eq!(describe("星海以外 2.mp4").title, "星海以外 2");
    }
    #[test]
    fn no_unrelated_seasons_and_preserve_numeric_titles() {
        assert_eq!(describe("1917.1080p.mkv").title, "1917");
        assert_eq!(describe("Love.Station.E02.mkv").episode, 2);
        assert_eq!(describe("海岸来信.S03E02.zh.srt").season, 3);
        assert_eq!(describe("海岸来信.第8集.简体.srt").season, 1);
    }
}
