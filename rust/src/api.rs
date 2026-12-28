use songguo_core::{search, DEMO};

pub struct SearchHit {
    pub id: String,
    pub title: String,
    pub kind: String,
    pub genre: String,
    pub poster: u8,
}

// Keep media bytes, platform handles and resource credentials out of the UI bridge.
pub fn search_catalog(query: String) -> Vec<SearchHit> {
    search(&DEMO, &query)
        .into_iter()
        .map(|work| SearchHit {
            id: work.id.to_owned(),
            title: work.title.to_owned(),
            kind: work.kind.to_owned(),
            genre: work.genre.to_owned(),
            poster: work.poster,
        })
        .collect()
}

/// File names only. Directories and connection details stay with the source adapter.
pub struct FileLabel {
    pub title: String,
    pub year: String,
    pub season: u16,
    pub episode: u16,
    pub edition: String,
}

pub fn describe_files(names: Vec<String>) -> Vec<FileLabel> {
    names
        .into_iter()
        .map(|name| {
            let m = songguo_core::library::describe(&name);
            FileLabel {
                title: m.title,
                year: m.year,
                season: m.season,
                episode: m.episode,
                edition: m.edition,
            }
        })
        .collect()
}
