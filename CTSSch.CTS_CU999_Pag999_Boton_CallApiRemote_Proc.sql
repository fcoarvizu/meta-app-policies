USE [Costos]
GO
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
/*	Autor		: Arvi
    Fecha		: 2026-07-23
    Descripcion	: Proyecto MES. Dado el API name que se recibe, obiene los datos necesarios para llamar a un SP remoto
					'puente' localizado en un server remoto que soporta llamado API via OaMethd
	Modificacion: 
*/
ALTER PROCEDURE CTSSch.CTS_CU999_Pag999_Boton_CallApiRemote_Proc
	@psApiName			VARCHAR(300)
	, @psIdRequest		VARCHAR(MAX)
	, @pnClaUbicacion	INT
	, @pnClaAnioMes		INT = NULL
	, @ptFechaIni		DATETIME = NULL
	, @ptFechaFin		DATETIME = NULL
	, @pnClaUsuarioMod	INT
	, @pnEsDebug		INT = 0
AS
BEGIN
SET NOCOUNT ON

    -- * Variables para el manejo del llamado de las APIs
	DECLARE @sPayload NVARCHAR(MAX) = ''
		, @sURL NVARCHAR(1000) = ''
		, @sBaseUrl NVARCHAR(500) 
		, @sEndPoint NVARCHAR(500) 
		, @sApigeeApiKey VARCHAR(8000)
        , @sMethod VARCHAR(10) = 'GET'
		, @nClaCfg271 INT = 271			-- * BaseUrl Inventario / API Key/ ContentType
		, @nClaCfg272 INT = 272			-- * Endpoint GetCtsIVecOperacion / Method
		, @nClaCfg273 INT = 273			-- * Endpoint GetMovProduccionCorte / Method
		, @nClaCfg274 INT = 274			-- * Endpoint GetCostoConsumoMpAceria / Method
		, @nClaCfg275 INT = 275			-- * BaseUrl Production / API Key/ ContentType
		, @sContentType VARCHAR(60)
   
   SELECT	 @sBaseUrl		= String1
			, @sApigeeApiKey	= String2 
			, @sContentType		= String3
	FROM CtsSch.CtsCatConfiguracion (NOLOCK) 
	WHERE ClaConfiguracion = CASE WHEN @psApiName = 'GetCostoConsumoMpAceria_Prod' THEN @nClaCfg275 ELSE @nClaCfg271 END

	SELECT @sEndPoint	= CASE WHEN @psApiName = 'GetCostoConsumoMpAceria_Prod' THEN String3 ELSE String1 END
		, @sMethod		= String2
	FROM CtsSch.CtsCatConfiguracion (NOLOCK) 
	WHERE ClaConfiguracion = CASE	WHEN @psApiName = 'GetCtsIVecOperacion' THEN @nClaCfg272
									WHEN @psApiName = 'GetMovProduccionCorte' THEN @nClaCfg273
									WHEN @psApiName IN ('GetCostoConsumoMpAceria_Inv', 'GetCostoConsumoMpAceria_Prod') THEN @nClaCfg274
							END

	SELECT @sURL = @sBaseUrl + @sEndPoint

	IF @psApiName = 'GetMovProduccionCorte'
	BEGIN
		SELECT @sURL = REPLACE(@sURL,'@@claUbicacion', CAST(@pnClaUbicacion AS VARCHAR(10)))
		SELECT @sURL = REPLACE(@sURL,'@@fechaInicio', CAST(CAST(@ptFechaIni AS DATE) AS VARCHAR(15)))
		SELECT @sURL = REPLACE(@sURL,'@@fechaFin', CAST(CAST(@ptFechaFin AS DATE) AS VARCHAR(15)))
	END
	ELSE IF @psApiName IN ('GetCostoConsumoMpAceria_Inv', 'GetCtsIVecOperacion', 'GetCostoConsumoMpAceria_Prod')
	BEGIN
		SELECT @sURL = REPLACE(@sURL,'@@claUbicacion',CAST(@pnClaUbicacion AS VARCHAR(10)))
		SELECT @sURL = REPLACE(@sURL,'@@periodo', CAST(@pnClaAnioMes AS VARCHAR(10)))
	END

	if @pnEsDebug = 1
		select 'Cu999.999BtnCallApiRemote A', @psApiName, @sURL 'URL', @sApigeeApiKey 'ApigeeApiKey', @psIdRequest 'IdRequest'
			, @sContentType '@sContentType', @sMethod '@sMethod', @sPayload 'Payload'

	/*EXEC master.dbo.sp_serveroption
		@server = 'LNK_CTS_DEAOFINET05',
		@optname = 'remote proc transaction promotion',
		@optvalue = 'false';*/

	EXEC LNK_CTS_DEAOFINET05.ventas.CtsSch.CallAPI_Bridge 
		@psURL                = @sURL
		, @psPostData         = @sPayload
		, @psIdRequest       = @psIdRequest
		, @pnClaUsuarioMod  = @pnClaUsuarioMod
		, @psApigeeApiKey   = @sApigeeApiKey
		, @psMethod         = @sMethod
		, @psApiName        = @psApiName
		, @pnEsDebug        = 0--@pnEsDebug
					
	/*EXEC master.dbo.sp_serveroption
		@server = 'LNK_CTS_DEAOFINET05',
		@optname = 'remote proc transaction promotion',
		@optvalue = 'true'*/

	declare @sApiResponse VARCHAR(MAX)
	if @pnEsDebug = 1
	begin
		select @sApiResponse = ResponseBody FROM LNK_CTS_DEAOFINET05.ventas.CtsSch.CtsAPICallLog with(nolock) where Id = @psIdRequest
		select 'Cu999.999BtnCallApiRemote D ', @psApiName, 'CtsAPICallLog: ', @sApiResponse AS LongText FOR XML PATH('')
	end 
	
SET NOCOUNT OFF
END
GO