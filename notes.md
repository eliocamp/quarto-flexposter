
# Quarto Flexposter

A quarto extension that uses typst to create a scientific poster using flexgrid-like ordering. 
Instead of setting the number of columns for the document or a fixed layout, it uses columns and rows (or rows and columns) to lay out the content. 

Classes are used to define special content boxes such as poster-header, footer, etc..., but it's all grid underneath. 

# Layout

The fundamental syntax is quarto's columns/rows fenced divs, which is converted to typst grid and stacks. 
So something like this:

```quarto
:::: {.columns}

::: {.column width = "50%"}

column 1 

:::

::: {.column width = "50%"}


column 2

:::

::::
```

Translates to something like this

```typst
#grid(columns: (50fr, 50fr), rows: (auto,), column-gutter: 1em, stroke: none,
grid.cell(fill: luma(225), inset: 12pt)[
column 1

],
grid.cell(fill: luma(225), inset: 12pt)[
column 2

]
```

Note: This example adds a luma fill to visualise the layout. 

Similarly, rows are also supported. including setting their height

```quarto
:::: {.columns}
::: {.column width="70%" align="horizon"}

::: {.rows}

::: {.row height="40%"}
Column 1 - Row 1
:::

:::

:::


::: {.column width="30%"}

::: {.rows}

::: {.row height="50%"}

Column 2 - Row 1

:::

::: {.row}

Column 2 - Row 2 

:::

:::
::::
```

Columns and rows can be nested recursively inside a `.column` or `.row`.

# Content

Content is rendered in boxes, using the heading, if exists with a customisable colour background:

```quarto
:::: {.columns}
::: {.column width="70%" align="horizon"}
# Introduction 

This is the introduction
:::

:::

::: {.column width="30%"}

::: {.rows}

::: {.row height="70%"}

# Methods and Data

This goes next to the introduction.

:::

::: {.row}

This goes below methods and data and has no heading

:::

:::
::::
```

## Syntactic Sugar

To make the syntax less verbose, we use syntactic sugar to compress  this at the cost of losing some flexibility. 
This would be the primary user-level API, but the user can chose to use explicit columns/rows if they need extra flexibility.  

There's two modes, "by-column and "by-row" depending on whether the user needs to layout content top to bottom or left to right. 

### by-column

This is the default (`layout-direction: by-column`).
Level 1 headings define columns, `---` starts a new row, and an empty `# {.stack}` starts a column whose following boxes are stacked vertically. 
Use `{.column}` on a heading to start another column after a stack.

```quarto
# Introduction

This is the introduction

# {.stack}

# Methods and data {height="70%"}

This goes next to the introduction.

#
This goes below methods and data and has no heading
```

and is equivalent to the previous example. 

### by-row 

Set `layout-direction: by-row` in the document YAML to switch to row-first mode:

```yaml
layout-direction: by-row
```

Level 1 headings define rows, `---` starts a new column, and an empty `# {.stack}` starts a row whose following boxes are arranged horizontally.
Use `{.row}` on a heading to start another row after a stack. 
Use `height` to size rows and `width` to size columns or individual boxes in a stack.


```quarto
# Introduction

This is the introduction

# {.stack}

# Methods and data {width="70%"}

This goes under to the introduction.

#
This goes next to methods and data and has no heading
```

### Local layout modes

Modes can be changed within a documemnt with a `.by-column` or `.by-row` fenced div. 
This will override the document mode only for that section. 
 
## Elements

(to-do)

Elements are handled with classes. 

- **title**: full width; solid colour; big font; space for title, author, affiliation, adds logos. 

- **footer**: ??

# Style

(to-do)

Style is handled with brand.yaml. 
This will set primary colours; typeface, etc... 
By separating it from the typst extension, we can make the both the style and the extension portable.
Making it possible to either use the Monash style in other contexts or the poster extension for other styles. 

## Monash guidelines

Source: https://www.monash.edu/brandbook/brand-elements

### Fonts

Source: https://www.monash.edu/brandbook/brand-elements/fonts 

Poster text defaults to Arial, with Liberation Sans as a fallback when Arial is
not installed. Set Quarto's `mainfont` or a brand base font to use a different
font. Fonts must be available to Typst on the rendering machine.

### Logo

Source: https://www.monash.edu/brandbook/brand-elements/our-logo

Various versions depending on colour scale. 

#### Colours 

Source: https://www.monash.edu/brandbook/brand-elements/colours



# TODO:

- Text aligment and justification
