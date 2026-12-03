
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

There's two modes, "column-first" and "row-first" depending on whether the user needs to layout content top to bottom or left to right. 

### Column-first mode

Level 1 headings define columns and `---` define rows and nested rows can be done with `{.stack}`. So this works: 

```quarto
# Introduction

This is the introduction

# {.stack}


# Methods and data {heigh=70%}

This goes next to the introduction.

#
This goes below methods and data and has no heading
```

and is equivalent to the previous example. 

### Row-first mode

Level 1 headings define rows and `---` define columns and nested columns can be done with `{.stack}`. So this works: 

```quarto
# Introduction

This is the introduction

# {.stack}

# Methods and data {heigh=70%}

This goes under to the introduction.

#
This goes next to methods and data and has no heading
```

 
## Elements

Elements are handled with classes.  Some possible ones 

- **header**: full width; solid colour; big font; space for title, author, affiliation, adds logos. 
* etc...

# Style

Style is handled with brand.yaml. 
This will set primary colours; typeface, etc... 
By separating it from the typst extension, we can make the both the style and the extension portable.
Making it possible to either use the Monash style in other contexts or the poster extension for other styles. 

## Monash guidelines

Source: https://www.monash.edu/brandbook/brand-elements

### Fonts

Source: https://www.monash.edu/brandbook/brand-elements/fonts 

Main font should be Helvetica Neue, fallback is Arial / Arial Narrow. 
We can't distribute Helvetica, but we can set it as the preferred font with Arial as fallback. Will be used if the user has it.  

### Logo

Source: https://www.monash.edu/brandbook/brand-elements/our-logo

Various versions depending on colour scale. 

#### Colours 

Source: https://www.monash.edu/brandbook/brand-elements/colours
