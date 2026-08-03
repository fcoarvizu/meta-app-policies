USE [ventas]
GO
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
CREATE TABLE CtsSch.CtsAPICallLog(
	[Id] [uniqueidentifier] NOT NULL,
	[URL] [nvarchar](max) NULL,
	[Method] [nvarchar](10) NULL,
	[RequestBody] [nvarchar](max) NULL,
	[ResponseStatus] [int] NULL,
	[Headers] [nvarchar](max) NULL,
	[CreatedAt] [datetime] NULL,
	[ResponseBody] [nvarchar](max) NULL,
	[UpdatedAt] [datetime] NULL,
	[DurationMilliseconds] [int] NULL,
	[RequestBy] [int] NULL,
PRIMARY KEY CLUSTERED 
(
	[Id] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, FILLFACTOR = 90, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]

GO
