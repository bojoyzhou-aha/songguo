//! Local catalog rules, independent of Flutter, the media engine and the network.
#![forbid(unsafe_code)]

pub mod library;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Work {
    pub id: &'static str,
    pub title: &'static str,
    pub kind: &'static str,
    pub genre: &'static str,
    pub poster: u8,
}

// Poster slots follow the 2 × 3 atlas in assets/sg3. IDs stay stable when sorted.
pub const DEMO: [Work; 6] = [
    Work {
        id: "coast",
        title: "海岸来信",
        kind: "剧集",
        genre: "悬疑",
        poster: 0,
    },
    Work {
        id: "stars",
        title: "星海以外",
        kind: "电影",
        genre: "科幻",
        poster: 1,
    },
    Work {
        id: "rain",
        title: "夜雨之后",
        kind: "电影",
        genre: "都市",
        poster: 2,
    },
    Work {
        id: "forest",
        title: "萤火森林",
        kind: "电影",
        genre: "动画",
        poster: 3,
    },
    Work {
        id: "snow",
        title: "雪线之上",
        kind: "电影",
        genre: "纪录",
        poster: 4,
    },
    Work {
        id: "train",
        title: "夏日慢车",
        kind: "电影",
        genre: "音乐",
        poster: 5,
    },
];

/// Match every term against a single work. An empty query browses the catalog.
pub fn search<'a>(catalog: &'a [Work], query: &str) -> Vec<&'a Work> {
    let terms: Vec<_> = query.split_whitespace().collect();
    catalog
        .iter()
        .filter(|work| {
            terms.iter().all(|term| {
                work.title.contains(term) || work.genre.contains(term) || work.kind.contains(term)
            })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blank_input_browses_in_original_order() {
        assert_eq!(search(&DEMO, " 　"), DEMO.iter().collect::<Vec<_>>());
    }

    #[test]
    fn partial_title_and_filters_are_intersected() {
        let hits = search(&DEMO, "海");
        assert_eq!(hits, [&DEMO[0], &DEMO[1]]);
        assert_eq!(search(&DEMO, " 海  电影 "), [&DEMO[1]]);
        assert_eq!(search(&DEMO, "动画"), [&DEMO[3]]);
        assert!(search(&DEMO, "悬疑 电影").is_empty());
        assert!(search(&DEMO, "未入库影片").is_empty());
    }

    #[test]
    fn identifiers_and_art_are_unique() {
        let mut ids = std::collections::HashSet::new();
        for (index, work) in DEMO.iter().enumerate() {
            assert!(ids.insert(work.id));
            assert_eq!(index, work.poster as usize);
        }
    }
}
