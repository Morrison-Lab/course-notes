# course-notes

A [Quarto](https://quarto.org/) extension that adds a "WWU courses" note to a notes page:
the courses before and after the page's topics, each linked to its WWU catalog entry.

The course lists are not written into the pages.
The filter reads a course-connections data file at render time,
by default [`data/course-connections.yml`](https://github.com/Morrison-Lab/csci201/blob/main/data/course-connections.yml) of [`Morrison-Lab/csci201`](https://github.com/Morrison-Lab/csci201),
and finds the page's topics by their `url` there, so editing that file updates every site that uses the extension.
It is used by the CSCI 201 notes sites [`mcs`](https://github.com/Morrison-Lab/mcs), [`ifp`](https://github.com/Morrison-Lab/ifp) and [`dsc`](https://github.com/Morrison-Lab/dsc).

The note is HTML only: slides and PDF handouts are unchanged.
It is a collapsed callout placed before the page's References heading, or at the end of a page without one.

## Installation

```bash
quarto add Morrison-Lab/course-notes
```

This installs the extension in `_extensions/Morrison-Lab/course-notes/`.
Update it the same way, not by hand.

## Usage

Add the filter and the site's published address to the project metadata (`_quarto.yml`):

```yaml
filters:
  - course-notes

course-notes:
  site-url: "https://morrison-lab.github.io/mcs/"
```

A page's address is `site-url` plus its path, with `.qmd` replaced by `.html`;
a topic whose `url` is that address, with or without a `#section`, belongs to the page.
A page that no topic names gets no note.

The other settings are optional:

```yaml
course-notes:
  data: "https://raw.githubusercontent.com/Morrison-Lab/csci201/main/data/course-connections.yml"
  max-age: 3600                 # seconds a fetched copy is reused
  title: "WWU courses"          # the callout's title
  map: "https://morrison-lab.github.io/csci201/chapters/course-connections.html"
  map-title: "Where CSCI 201 Fits"
```

## The data file

The filter reads these keys of the YAML file:

- `topics`: each with an `id`, the `course` id that teaches it and the `url` of its notes page.
- `courses`: each with an `id` and a `code` such as `CSCI 305`.
  The course whose `role` is `this` is the one the notes serve, and the note leaves it out.
- `links`: each with `from` and `to`, a topic id or a list of them.
  A link into one of the page's topics puts the `from` topic's course under "Before this";
  a link out of one puts the `to` topic's course under "After this".
- `banner_term`: the WWU Banner term, such as `"202710"`, that each catalog link is built for.

## Caching and failures

The file is cached in `.quarto/course-notes/` and fetched again at most once per `max-age`,
so a site render fetches it once rather than once per page.
A fetched file replaces the cache only if it reads as course-connections data (it has `topics` and `courses`),
so an HTTP error page never does.
When a fetch fails, the cached copy of any age is used, and the next attempt waits a minute.
When there is no usable data, or the data has a mistake, the filter writes a message to stderr and leaves the page without the note, so the render still succeeds.

A topic whose `url` is a site's root (`https://example.org/notes/`) does not match the site's `index.qmd`, whose address is `.../index.html`.
