USE [Costos]
GO
/****** Object:  StoredProcedure [CTSSch].[CTS_CU113_Pag999_Boton_CPMRObtenerComposicion_Prc]    Script Date: 7/8/2026 9:08:25 AM ******/
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
/*
select distinct 'sp_helptext ' + t1.name from sysobjects t1, syscomments t2
where t1.id = t2.id and t1.type= 'p' and t2.text like '%CTSSch.tmpMermaAceriasNet%'

sp_helptext CTS_CU113_Pag999_Boton_CalculaCpmR_Proc
sp_helptext 'ctssch.CTS_CU113_Pag999_Boton_CPMRObtenerComposicion_Prc'
*/



/*
$INI_GENERAL       
&
      |Autor       : DCS-ARODRIGUEZR
      |Fecha       : 19/may/2017 11:56:38 
      |Descripcion : Proceso para Obtener Composiciones de las UN previas al CPM
      |Cambios     :  
					-- 12Mzo2018 DamarisMR: Se agrega opcion para que el proceso se pueda correr con varias ubicaciones a la Distribucion.
					-- 20260723 Arvi. Proyecto MES. Llamados de 3 sps de acerias se manejaran ahora por medio de API. Como
								la version del servidor de BD de costos no soporta llamado de APIs, se llama un SP generico 
								localizado en un servidor 'puente' el cual si soporta llamado de APIs.
&$FIN_GENERAL
*/
ALTER PROCEDURE	[CTSSch].[CTS_CU113_Pag999_Boton_CPMRObtenerComposicion_Prc_TEST ]	
	  @pnClaAnioMes		  INT 
	, @pnClaEscenario	  INT = 1
	, @pnClaUnidadNegocio INT
	, @pnClaUbicacion	  INT 
	, @pnClaUsuarioMod	  INT 
	, @psNombrePcMod	  VARCHAR(64) 
	, @psClaUbicaciones	  VARCHAR(2000) = ''			-- DamarisMR 12Mzo2018
	, @pnEsDebug			INT = 0

AS
BEGIN
SET NOCOUNT ON
	
	/*******************************************
	Si ya es un mes publicado ya no puedo volverme a traer los datos.
	********************************************/     
 --   IF EXISTS (SELECT 1 FROM CTSSch.CtsCatAnioMes AS ccam WITH (NOLOCK) WHERE ClaAnioMes =  @pnClaAnioMes AND ccam.EsMesPublicado=1)
	--BEGIN
	--	RETURN
	--END
	
	DECLARE @CmdSql VARCHAR(MAX)=''
	DECLARE @nPorcRendimientoAce NUMERIC(18,6) = 0.0
	DECLARE @nPorcRendimientoLam NUMERIC(18,6) = 0.0
	DECLARE @nPorcComposicionAce NUMERIC(18,6) = 0.0
	DECLARE @nPorcComposicionLam NUMERIC(18,6) = 0.0
	DECLARE @nAplicaCostoDePatioAceria INT = 0
	
	DECLARE @sIdRequest	VARCHAR(MAX)
		, @sApiResponse VARCHAR(MAX)

	-- * Para contener resultado API GetCostoConsumoMpAceria Inventarios
	IF OBJECT_ID('tempdb..#ColValidas') IS NOT NULL 
		DROP TABLE #ColValidas;
	
	CREATE TABLE #ColValidas(
		ClaUbicacion INT
		, ClaColada INT
		, ClaHorno /*INT*/VARCHAR(60)
		, ClaSecuencia INT
		, ClaTurno INT
		, ClaMolino INT
		, EsColadaValida INT
	)

	-- * Para contener resultado API GetCostoConsumoMpAceria Produccion
	DECLARE @tblCtsTraConsumoMPAceria TABLE(
		claUbicacion            INT
        , periodo               INT
        , claArticulo           INT
        , descArticulo          VARCHAR(300)
        , claArticuloMP         INT
        , descArticuloMP        VARCHAR(300)
        , claHorno              INT
        , nomHorno              VARCHAR(300)
        , claMolino             INT
        , descMolino            VARCHAR(300)
        , claTurno              INT
        , descTurno             VARCHAR(300)
        , claColada             INT
        , claSecuencia          INT
        , tonProdArticulo       NUMERIC(22,6)
        , tonCargaArticuloMP    NUMERIC(22,6)
        , claTipoInventario     INT
        , claTipoInventarioMP   INT
        , esColadaValida        INT
	)
   
	DECLARE @tUbicaciones TABLE( ClaUbicacion INT, ClaUnidadNegocio INT, Procesada INT )		-- DamarisMR 09Mzo2018
					
    CREATE TABLE #Composicion(
		ClaAnioMes		INT,			ClaUbicacion		INT,	
		ClaArticulo		INT,			ClaArticuloMP		INT,	
		PorcComposicion NUMERIC(22,8),	PorcComposicionOrig NUMERIC(22,8),
		EsArticuloSegDesp	INT DEFAULT 0)
	
    CREATE TABLE #ComposicionAce(
      ClaUbicacion		INT,			ClaAnioMes			INT,	
		ClaArticulo			INT,			TonProdArticulo		NUMERIC(22,4),	
		ClatipoInventario	INT,			ClaArticuloMP		INT,
      TonCargaArticuloMP	NUMERIC(22,4),	ClaTipoInventarioMP INT,	
		PorcComposicion		NUMERIC(22,4))

    DECLARE @ComposicionRendimiento TABLE (
		ClaAnioMes				INT,	
		ClaUbicacion			INT,			
		ClaFamilia				INT,			
		TonsProd					NUMERIC(22,4),	
		TonsCargaMP				NUMERIC(22,4),	
		RendimientoPorc		NUMERIC(22,4),
		AgregadoTonsCargaMP	NUMERIC(22,4),
		NuevoRendimientoPorc	NUMERIC(22,4)
	)


	CREATE TABLE #tblOperacionProduccion (
		ClaUbicacion	INT,
		Periodo			INT,
		ClaArticulo		INT,
		ClaGrupoCosteo	INT,
		TonsProd		NUMERIC(22,4),
		ClaCrc			INT
	)

	DECLARE @tmpSumPorcComposicion TABLE (
		ClaUbicacion INT, 
		ClaArticulo INT, 
		ClaFamilia INT, 
		SumPorcComposicion NUMERIC(22,8), 
		Faltante NUMERIC(22,8)
	)
	
	CREATE TABLE #ComposicionMid (
		ClaAnioMes INT,
		ClaUbicacion INT,
		ClaArticulo INT,
		ClaArticuloMP INT,
		ClaveArtComposicion VARCHAR(20),
		NomArtComposicion VARCHAR(250),
		CantComposicion INT,
		UnidadMedida VARCHAR(20))


	
	CREATE TABLE #sumPlo(
		ClaAnioMes		INT, 
		ClaEscenario	INT, 
		ClaUbicacion	INT, 
		ClaArticulo		INT, 
		Toneladas		INT
	)	


	
	IF (@psNombrePcMod IS NULL)		SET @psNombrePcMod	= HOST_NAME()
    IF (@pnClaUsuarioMod IS NULL)	SET @pnClaUsuarioMod= 0		


	-- DamarisMR 09Mzo2018
	IF ISNULL(@psClaUbicaciones,'') <>''
		BEGIN 
			INSERT INTO @tUbicaciones(ClaUbicacion, ClaUnidadNegocio, Procesada)
			SELECT u.ClaUbicacion, u.ClaUnidadNegocio, 0
			FROM   CTSSch.CtsTiCatUbicacionVw u 
			WHERE  u.ClaUbicacion IN (SELECT Valor FROM CTSSch.CtsSplitFn(@psClaUbicaciones,','))
		END
	ELSE
		BEGIN
			INSERT INTO @tUbicaciones(ClaUbicacion, ClaUnidadNegocio, Procesada)
			SELECT u.ClaUbicacion, u.ClaUnidadNegocio, 0
			FROM   CTSSch.CtsTiCatUbicacionVw u 
			WHERE  ( u.ClaUnidadNegocio = @pnClaUnidadNegocio OR ISNULL(@pnClaUnidadNegocio, -1) = -1 ) 
			   AND ( ClaUbicacion = @pnClaUbicacion OR ISNULL(@pnClaUbicacion, -1) = -1 ) 
		END 


	/*
	A Muro. 07/May/2020. Verificar si se utilizara el Costo Mezcla
		Inicio. Obtener configuracion
	*/
	SELECT @nAplicaCostoDePatioAceria = Valor1
	FROM CTSSch.CtsCatConfiguracion
	WHERE ClaConfiguracion = 259

	/*
	A Muro. 07/May/2020. Verificar si se utilizara el Costo Mezcla
		Final. Obtener configuracion
	*/


	WHILE (SELECT COUNT(*) FROM @tUbicaciones WHERE Procesada = 0) > 0			-- DamarisMR 09Mzo2018
		BEGIN 
			-- DamarisMR 09Mzo2018
			SELECT TOP 1 @pnClaUbicacion = ClaUbicacion FROM @tUbicaciones WHERE Procesada = 0
			SELECT TOP 1 @pnClaUnidadNegocio = ClaUnidadNegocio FROM @tUbicaciones WHERE ClaUbicacion = @pnClaUbicacion AND Procesada = 0

			
			--IF @pnClaUnidadNegocio = 1			GOTO Patios
			--IF @pnClaUnidadNegocio = 2			GOTO Acerias
			--IF @pnClaUnidadNegocio NOT IN(1,2)	GOTO Resto
	
			/*******************************************
			* Composiciones de Patios de SAMP
			*******************************************/
			IF @pnClaUnidadNegocio = 1
			BEGIN 
				/**INSERT INTO #Composicion (ClaAnioMes, ClaUbicacion, ClaArticulo, ClaArticuloMP, PorcComposicion)
				EXEC CTSSch.CTS_CU999_Pag999_Boton_ConexionRemota_Proc		@psNomSistema	  = '@@ConexionRemota_199',	
																			@pnPROCID		  = @@PROCID,
																			@pnClaUbicacion	  = 0, 
																			@psSp			  = 'AmpRntObtenerComposicion',
																		@psSpNomParametros='@AnioMes,@Retorna,@Crear,@Debug,@pnClaUbicacion',
																			@pv1			  = @pnClaAnioMes,
																			@pv2			  = 1,
																			@pv3			  = 1,
																			@pv4			  = 0,
																			@pv5			  = @pnClaUbicacion**/
				

				-- Para el caso de Patio Ramos, la composicion para ciertos productos se obtendra de los movimientos internos
				IF @pnClaUbicacion = 283
				BEGIN
					DECLARE @tFechaIni			DATETIME
					DECLARE @tFechaFin			DATETIME

					-- Obtener primero y ultimo dia del mes
					SET @tFechaIni = CONVERT(VARCHAR(8),(@pnClaAnioMes * 100) + 1)
					SET @tFechaFin = DATEADD(mm,1,@tFechaIni)
					--SET @tFechaFin = DATEADD(ss,-1,@tFechaFin)

					SELECT @sIdRequest = NEWID()

					EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'false';

					INSERT INTO #Composicion (ClaUbicacion, ClaAnioMes, ClaArticulo, ClaArticuloMP, PorcComposicion)
					EXEC CTSSch.CTS_CU999_Pag999_Boton_CallApiRemote_Proc
						@psApiName			= 'GetMovProduccionCorte'
						, @psIdRequest       = @sIdRequest
						, @pnClaUbicacion	= 22						-- * Fijo, solo aplica para Ramos
						, @ptFechaIni		= @tFechaIni
						, @ptFechaFin		= @tFechaFin
						, @pnClaUsuarioMod  = @pnClaUsuarioMod
						, @pnEsDebug        = 0--@pnEsDebug
					
					EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'true';

					if @pnEsDebug = 1
					begin
						select @sApiResponse = ResponseBody FROM LNK_CTS_DEAOFINET05.ventas.CtsSch.CtsAPICallLog with(nolock) where Id = @sIdRequest
						select '11. 113.999BtnCpmrObtieneComp, GetMovProduccionCorte', '#Composicion', * FROM #Composicion
						select '12. 113.999BtnCpmrObtieneComp, GetMovProduccionCorte ', 'CtsAPICallLog: ', @sApiResponse AS LongText FOR XML PATH('')
						return--
					end

					-- Fijo
					UPDATE #Composicion
					SET
						ClaUbicacion = 283,
						PorcComposicion = 100

					/*					
					-- Placa y estructura
					INSERT INTO #Composicion (ClaAnioMes, ClaUbicacion, ClaArticulo, ClaArticuloMP, PorcComposicion)
					VALUES (@pnClaAnioMes, @pnClaUbicacion, 259468, 259466, 100.0)

					-- Mixto
					INSERT INTO #Composicion (ClaAnioMes, ClaUbicacion, ClaArticulo, ClaArticuloMP, PorcComposicion)
					VALUES (@pnClaAnioMes, @pnClaUbicacion, 259471, 259465, 100.0)

					-- CH15-MOTORES,REBABA Y BRIQUETA DE HIERRO
					INSERT INTO #Composicion (ClaAnioMes, ClaUbicacion, ClaArticulo, ClaArticuloMP, PorcComposicion)
					VALUES (@pnClaAnioMes, @pnClaUbicacion, 259481, 259488, 100.0)
					*/
				END



				-- Copiar porcentaje original de composision, solo para tenerlo como respaldo
				UPDATE #Composicion
				SET
					PorcComposicionOrig = PorcComposicion
				WHERE ClaUbicacion = @pnClaUbicacion

				--GOTO Grabar
				--EXEC LNK_RNT_DEAOFINET04.Operacion.AmpSch.AmpRntObtenerComposicion @AnioMes = @pnClaAnioMes, @Retorna= 1, @Crear = DEFAULT, @Debug = DEFAULT
			END
        
			/*******************************************
			 * Composiciones de Acerias
			 *******************************************/
			IF @pnClaUnidadNegocio = 2
			BEGIN 
				DELETE FROM #ComposicionAce
				
				--#region API GetCostoConsumoMpAceria INV
				DELETE #ColValidas
				SELECT @sIdRequest = NEWID()

				EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'false';

				INSERT INTO #ColValidas (ClaUbicacion, ClaColada, ClaHorno, ClaSecuencia, ClaTurno, ClaMolino, EsColadaValida)
				EXEC CTSSch.CTS_CU999_Pag999_Boton_CallApiRemote_Proc
					@psApiName			= 'GetCostoConsumoMpAceria_Inv'
					, @psIdRequest       = @sIdRequest
					, @pnClaUbicacion	= @pnClaUbicacion
					, @pnClaAnioMes		= @pnClaAnioMes
					, @pnClaUsuarioMod  = @pnClaUsuarioMod
					, @pnEsDebug        = 0--@pnEsDebug

				EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'true';

				if @pnEsDebug = 1
				begin
					select @sApiResponse = ResponseBody FROM LNK_CTS_DEAOFINET05.ventas.CtsSch.CtsAPICallLog with(nolock) where Id = @sIdRequest
					select '13. 113.999BtnCpmrObtieneComp, GetCostoConsumoMpAceria_Inv', '#ColValidas', * FROM #ColValidas
					select '14. 113.999BtnCpmrObtieneComp, GetCostoConsumoMpAceria_Inv ', 'CtsAPICallLog: ', @sApiResponse AS LongText FOR XML PATH('')
				end
				--#endregion API GetCostoConsumoMpAceria INV

				--#region API GetCostoConsumoMpAceria PROD
				DELETE @tblCtsTraConsumoMPAceria
				SELECT @sIdRequest = NEWID()

				EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'false';

				INSERT INTO @tblCtsTraConsumoMPAceria (claUbicacion, periodo, claArticulo, descArticulo, claArticuloMP, descArticuloMP
					, claHorno, nomHorno, claMolino, descMolino, claTurno, descTurno, claColada, claSecuencia, tonProdArticulo, tonCargaArticuloMP
					, claTipoInventario, claTipoInventarioMP, esColadaValida)
				EXEC CTSSch.CTS_CU999_Pag999_Boton_CallApiRemote_Proc
					@psApiName			= 'GetCostoConsumoMpAceria_Prod'
					, @psIdRequest       = @sIdRequest
					, @pnClaUbicacion	= @pnClaUbicacion
					, @pnClaAnioMes		= @pnClaAnioMes
					, @pnClaUsuarioMod  = @pnClaUsuarioMod
					, @pnEsDebug        = 0--@pnEsDebug

				EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'true';

				if @pnEsDebug = 1
				begin
					select @sApiResponse = ResponseBody FROM LNK_CTS_DEAOFINET05.ventas.CtsSch.CtsAPICallLog with(nolock) where Id = @sIdRequest
					select '13. 113.999BtnCpmrObtieneComp, GetCostoConsumoMpAceria_Prod', '@tblCtsTraConsumoMPAceria', * FROM @tblCtsTraConsumoMPAceria
					select '14. 113.999BtnCpmrObtieneComp, GetCostoConsumoMpAceria_Prod ', 'CtsAPICallLog: ', @sApiResponse AS LongText FOR XML PATH('')
				end
				--#endregion API GetCostoConsumoMpAceria PROD
    
				--#region Union del resultado de las 2 APIs
				/* QUERY MP (PQ): @tblCtsTraConsumoMPAceria (ENDPOINT PRODUCCIÓN) y #ColValidas (ENDPOINT INVENTARIOS)
					FILTRAR REGISTROS POR EsColadaValida = 1*/
				;WITH DatosFiltrados AS
				(
					SELECT ACE.*
					FROM @tblCtsTraConsumoMPAceria ACE
					INNER JOIN (SELECT DISTINCT ClaUbicacion, ClaColada, ClaHorno FROM #ColValidas WHERE EsColadaValida = 1) X
						ON (X.ClaUbicacion = ACE.ClaUbicacion AND X.ClaColada = ACE.ClaColada AND X.ClaHorno = ACE.claHorno)
					WHERE ACE.esColadaValida = 1
				),
				ProductoAgr AS
				(
					SELECT ClaUbicacion, ClaArticulo, Tons = SUM(TonProdArticulo)
					FROM DatosFiltrados
					GROUP BY ClaUbicacion, ClaArticulo
				)
				INSERT INTO #ComposicionAce (ClaUbicacion, ClaAnioMes, ClaArticulo, TonProdArticulo, ClatipoInventario, ClaArticuloMP
					, TonCargaArticuloMP, ClaTipoInventarioMP, PorcComposicion)
				SELECT D.ClaUbicacion
					, D.Periodo
					, D.ClaArticulo
					, P.Tons AS TonProdArticulo
					, D.ClaTipoInventario
					, D.ClaArticuloMP
					, SUM(D.TonCargaArticuloMP) AS TonCargaArticuloMP
					, D.ClaTipoInventarioMP
					, (SUM(D.TonCargaArticuloMP) / P.Tons) * 100.0 AS PorcentajeMP
				FROM DatosFiltrados D
				INNER JOIN ProductoAgr P ON (P.ClaUbicacion = D.ClaUbicacion AND P.ClaArticulo = D.ClaArticulo)
				GROUP BY D.ClaUbicacion, D.Periodo, D.ClaArticulo, P.Tons, D.ClaTipoInventario, D.ClaArticuloMP, D.ClaTipoInventarioMP

				/* QUERY LAM (VARILLA/ALAMBRÓN): @tblCtsTraConsumoLam [ENDPOINT PRODUCCIÓN] y #SecValidas [ENDPOINT INVENTARIOS]
				FILTRAR REGISTROS POR EsColadaValida = 0      */
				;WITH DatosFiltrados AS
				(
				SELECT ACE.* FROM @tblCtsTraConsumoMPAceria ACE--@tblCtsTraConsumoLam ACE
				INNER JOIN ( SELECT DISTINCT ClaUbicacion, ClaMolino, ClaTurno, ClaSecuencia FROM #ColValidas WHERE EsColadaValida = 0)x--#SecValidas) X
					ON (X.ClaUbicacion = ACE.ClaUbicacion
						AND X.ClaMolino    = ACE.ClaMolino
						AND X.ClaTurno     = ACE.ClaTurno
						AND X.ClaSecuencia = ACE.ClaSecuencia)
				WHERE ACE.esColadaValida = 0
				),
				ProductoAgr AS
				(
					SELECT ClaUbicacion, ClaArticulo, Tons = SUM(TonProdArticulo)
					FROM DatosFiltrados
					GROUP BY ClaUbicacion , ClaArticulo
				)
				INSERT INTO #ComposicionAce (ClaUbicacion, ClaAnioMes, ClaArticulo, TonProdArticulo, ClatipoInventario, ClaArticuloMP
					, TonCargaArticuloMP, ClaTipoInventarioMP, PorcComposicion)
				SELECT D.ClaUbicacion
					, D.Periodo
					, D.ClaArticulo
					, P.Tons AS TonProdArticulo
					, D.ClaTipoInventario
					, D.ClaArticuloMP
					, SUM(D.TonCargaArticuloMP) AS TonCargaArticuloMP
					, D.ClaTipoInventarioMP
					, (SUM(D.TonCargaArticuloMP) / P.Tons) * 100.0 AS PorcentajeMP
				FROM DatosFiltrados D
				INNER JOIN ProductoAgr P ON (P.ClaUbicacion = D.ClaUbicacion AND P.ClaArticulo = D.ClaArticulo)
				GROUP BY D.ClaUbicacion, D.Periodo, D.ClaArticulo, P.Tons, D.ClaTipoInventario, D.ClaArticuloMP, D.ClaTipoInventarioMP;

				if @pnEsDebug = 1
				begin
					select '15. 113.999BtnCpmrObtieneComp', '#ComposicionAce', * FROM #ComposicionAce
				end
				--#endregion Union del resultado de las 2 APIs

				INSERT INTO #Composicion (ClaAnioMes,ClaUbicacion,ClaArticulo,ClaArticuloMP,PorcComposicion)
				SELECT ClaAnioMes,ClaUbicacion,ClaArticulo,ClaArticuloMP,PorcComposicion 
				FROM #ComposicionAce 
				WHERE ClaAnioMes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion

				if @pnEsDebug = 1
				begin
					select '16. 113.999BtnCpmrObtieneComp', '#Composicion', * FROM #Composicion
				end

				-- Copiar porcentaje original de composision, solo para tenerlo como respaldo
				UPDATE #Composicion
				SET
					PorcComposicionOrig = PorcComposicion
				WHERE ClaAnioMes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion

				-- Agrupar Produccion en base a familia
				DELETE FROM @ComposicionRendimiento

				INSERT INTO @ComposicionRendimiento (
					ClaAnioMes,
					ClaUbicacion,
					ClaFamilia,
					TonsProd
				)
				SELECT
					prod.ClaAnioMes,
					prod.ClaUbicacion,
					prod.ClaFamilia,
					TonsProd = SUM(prod.TonsProd)
				FROM CTSSch.CtsTraProduccionVw prod (NOLOCK)
				INNER JOIN CTSSch.CtsAceCatAgrupadorProcesoVw agrupProcesoInt (NOLOCK)
					ON agrupProcesoInt.ClaUbicacion = prod.ClaUbicacion
					AND agrupProcesoInt.ClaCrc = prod.ClaCrc
					AND agrupProcesoInt.ClaMaquina = prod.ClaMaquina
					AND agrupProcesoInt.EsUltimoProceso = 1
				WHERE prod.ClaAnioMes = @pnClaAnioMes
					AND prod.ClaEscenario = 1 --Fijo
					AND prod.ClaUbicacion = @pnClaUbicacion
				GROUP BY
					prod.ClaAnioMes,
					prod.ClaUbicacion,
					prod.ClaFamilia


				-- Actualizar toneladas de consumo
				UPDATE compRend
				SET
					TonsCargaMP = 
						(
							SELECT 
								SUM(comp.TonCargaArticuloMP)
							FROM #ComposicionAce comp
							INNER JOIN CTSSch.CtsArtCatArticuloVw art (NOLOCK)
								ON art.ClaArticulo = comp.ClaArticulo
								AND art.ClaTipoInventario = 1
							WHERE comp.ClaAnioMes = compRend.ClaAnioMes
								AND comp.ClaUbicacion = compRend.ClaUbicacion
								AND art.ClaFamilia = compRend.ClaFamilia
						)
				FROM @ComposicionRendimiento compRend
				WHERE compRend.ClaAnioMes = @pnClaAnioMes
					AND compRend.ClaUbicacion = @pnClaUbicacion

				
				-- Calcular rendimiento
				UPDATE @ComposicionRendimiento 
				SET
					RendimientoPorc = (ISNULL((TonsCargaMP / NULLIF(TonsProd, 0.0)), 0.0)) * 100.0
				WHERE ClaAnioMes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion


				-- Calcular Rendimiento de Aceria (Produccion Buena)
				SELECT 
					@nPorcRendimientoAce = ISNULL(ABS(rpt1.Valor) / NULLIF(rpt2.Valor, 0.0), 0.0)
				FROM CTSSch.CTSTraCostosProduccionRpt rpt1 (NOLOCK)
				INNER JOIN CTSSch.CTSTraCostosProduccionRpt rpt2 (NOLOCK)
					ON rpt2.ClaAnioMes = rpt1.ClaAnioMes
					AND rpt2.ClaUbicacion = rpt1.ClaUbicacion
					AND rpt2.ClaRubro = rpt1.ClaRubro
					AND rpt2.ClaEscenario = rpt1.ClaEscenario
					AND rpt2.ClaConcepto = 3 --PQB Produccion
				WHERE rpt1.ClaAnioMes = @pnClaAnioMes
					AND rpt1.ClaUbicacion = @pnClaUbicacion
					AND rpt1.ClaRubro = 2 -- Aceria
					AND rpt1.ClaEscenario = 2 -- Fijo
					AND rpt1.ClaConcepto = 1 --Carga Metalica

				-- Calcular Rendimiento de Laminacion (Produccion Buena)
				SELECT 
					@nPorcRendimientoLam = ISNULL(ABS(rpt1.Valor) / NULLIF(rpt2.Valor, 0.0), 0.0)
				FROM CTSSch.CTSTraCostosProduccionRpt rpt1 (NOLOCK)
				INNER JOIN CTSSch.CTSTraCostosProduccionRpt rpt2 (NOLOCK)
					ON rpt2.ClaAnioMes = rpt1.ClaAnioMes
					AND rpt2.ClaUbicacion = rpt1.ClaUbicacion
					AND rpt2.ClaRubro = rpt1.ClaRubro
					AND rpt2.ClaEscenario = rpt1.ClaEscenario
					AND rpt2.ClaConcepto = 2 --Produccion Laminacion
				WHERE rpt1.ClaAnioMes = @pnClaAnioMes
					AND rpt1.ClaUbicacion = @pnClaUbicacion
					AND rpt1.ClaRubro = 3 -- Laminacion
					AND rpt1.ClaEscenario = 2 -- Fijo
					AND rpt1.ClaConcepto = 1 --Carga al Molino



				-- Calcular Composicion de Aceria
				SELECT 
					@nPorcComposicionAce = ISNULL(SUM(TonsCargaMP) / NULLIF(SUM(TonsProd), 0.0), 0.0)
				FROM @ComposicionRendimiento
				WHERE ClaAnioMes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion
					AND ClaFamilia = 73 -- PQB


				-- Calcular Composicion de Laminacion
				SELECT 
					@nPorcComposicionLam = ISNULL(SUM(TonsCargaMP) / NULLIF(SUM(TonsProd), 0.0), 0.0)
				FROM @ComposicionRendimiento
				WHERE ClaAnioMes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion
					AND ClaFamilia <> 73 -- Diferente de PQB


				-- Calcular Agregado de Carga Por Familia
				UPDATE compRend
				SET
					compRend.AgregadoTonsCargaMP = TonsProd * 
						CASE WHEN ClaFamilia = 73 THEN 
							(@nPorcRendimientoAce - @nPorcComposicionAce)
						ELSE
							(@nPorcRendimientoLam - @nPorcComposicionLam)
						END
				FROM @ComposicionRendimiento compRend
				WHERE ClaAnioMes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion


				-- Calcular nuevo Rendimiento por Familia
				UPDATE compRend
				SET
					compRend.NuevoRendimientoPorc = ISNULL((TonsCargaMP + AgregadoTonsCargaMP) / NULLIF(TonsProd, 0.0), 0.0) * 100.0
				FROM @ComposicionRendimiento compRend
				WHERE ClaAnioMes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion



				-- Obtener agrupado por articulo para determinar porcentaje a ajustar
				DELETE FROM @tmpSumPorcComposicion

				INSERT INTO @tmpSumPorcComposicion
				SELECT	mp.ClaUbicacion, art.ClaArticulo, art.ClaFamilia, SUM(PorcComposicion), 0.0
				FROM	#Composicion mp
				INNER JOIN CTSSch.CtsArtCatArticuloVw art 
					ON art.ClaArticulo = mp.ClaArticulo
					AND art.ClaTipoInventario = 1
				WHERE mp.ClaAnioMes = @pnClaAnioMes 
					AND mp.ClaUbicacion = @pnClaUbicacion
				GROUP BY mp.ClaUbicacion, art.ClaArticulo, art.ClaFamilia

				-- Calcular el faltante o sobrante
				UPDATE sumCompArt
					SET
						sumCompArt.Faltante = (compRend.NuevoRendimientoPorc - sumCompArt.SumPorcComposicion)
				FROM @tmpSumPorcComposicion sumCompArt
				INNER JOIN @ComposicionRendimiento compRend
					ON compRend.ClaUbicacion = sumCompArt.ClaUbicacion
					AND compRend.ClaFamilia = sumCompArt.ClaFamilia
				WHERE sumCompArt.ClaUbicacion = @pnClaUbicacion


				-- Actualizar porcentaje de composicion
				UPDATE mp
				SET	   mp.PorcComposicion = (mp.PorcComposicion + (sf.Faltante * (mp.PorcComposicion / sf.SumPorcComposicion)))
				FROM	#Composicion mp
				INNER JOIN CTSSch.CtsArtCatArticuloVw art 
					ON art.ClaArticulo = mp.ClaArticulo
					AND art.ClaTipoInventario = 1
				INNER JOIN @tmpSumPorcComposicion sf 
					ON sf.ClaArticulo = mp.ClaArticulo 
					AND sf.ClaFamilia = art.ClaFamilia
				WHERE	mp.ClaAnioMes = @pnClaAnioMes 
					AND mp.ClaUbicacion = @pnClaUbicacion
					AND sf.SumPorcComposicion != 0



				---- Obtener informacion de la Aceria
				DELETE FROM #tblOperacionProduccion

				SELECT @sIdRequest = NEWID()

				EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'false';
						
				INSERT INTO #tblOperacionProduccion (
					ClaUbicacion,
					Periodo,
					ClaArticulo, 
					ClaGrupoCosteo, 
					TonsProd, 
					ClaCrc
				)
				EXEC CTSSch.CTS_CU999_Pag999_Boton_CallApiRemote_Proc
					@psApiName			= 'GetCtsIVecOperacion'
					, @psIdRequest       = @sIdRequest
					, @pnClaUbicacion	= @pnClaUbicacion
					, @pnClaAnioMes		= @pnClaAnioMes
					, @pnClaUsuarioMod  = @pnClaUsuarioMod
					, @pnEsDebug        = 0--@pnEsDebug

				EXEC master.dbo.sp_serveroption
						@server = 'LNK_CTS_DEAOFINET05',
						@optname = 'remote proc transaction promotion',
						@optvalue = 'true';

				if @pnEsDebug = 1
				begin
					select @sApiResponse = ResponseBody FROM LNK_CTS_DEAOFINET05.ventas.CtsSch.CtsAPICallLog with(nolock) where Id = @sIdRequest
					select '15. 113.999BtnCpmrObtieneComp, GetCtsIVecOperacion', '#tblOperacionProduccion', * FROM #tblOperacionProduccion
					select '16. 113.999BtnCpmrObtieneComp, GetCtsIVecOperacion ', 'CtsAPICallLog: ', @sApiResponse AS LongText FOR XML PATH('')
					return--
				end


				-- Convertir a toneladas
				UPDATE #tblOperacionProduccion
				SET
					TonsProd = (TonsProd / 1000.0)

					
				-- Almacenar informacion relacionada con la Produccion y Carga
				DELETE
				FROM CTSSch.CTSTraAceriaCargaProduccion
				WHERE ClaAniomes = @pnClaAnioMes
					AND ClaUbicacion = @pnClaUbicacion

				INSERT INTO CTSSch.CTSTraAceriaCargaProduccion (
					ClaAniomes,
					ClaUbicacion,
					ClaAceriaCargaProduccion,
					NomAceriaCargaProduccion,
					ClaGrupoCosteo,
					Toneladas,
					EsProduccionOCarga,
					FechaUltimaMod,
					ClaUsuarioMod,
					NombrePcMod
				)
				SELECT 
					ClaAniomes = @pnClaAnioMes,
					ClaUbicacion = @pnClaUbicacion,
					ClaAceriaCargaProduccion = operProd.ClaArticulo,
					NomAceriaCargaProduccion = 
						(
							CASE 
								WHEN operProd.ClaGrupoCosteo IN (1002) THEN
									'Produccion Aceria'
								WHEN operProd.ClaGrupoCosteo IN (1003, 1006, 302104, 6811, 6813, 6816, 6820, 6823, 6826, 6830, 6833, 6836, 6840, 6843, 6846, 6850, 6853, 6856, 6860, 6863, 6866) THEN
									'Produccion Laminacion'
								WHEN operProd.ClaGrupoCosteo IN (9999) AND operProd.ClaArticulo = 10001  THEN
									'Carga Metalica'
								WHEN operProd.ClaGrupoCosteo IN (9999) AND operProd.ClaArticulo = 10002  THEN
									'Carga Molino'
								ELSE
									'????'
							END
						),
					ClaGrupoCosteo = operProd.ClaGrupoCosteo,
					Toneladas = operProd.TonsProd,
					EsProduccionOCarga = 
						(
							CASE 
								WHEN operProd.ClaGrupoCosteo IN (1002, 1003, 1006, 302104, 6811, 6813, 6816, 6820, 6823, 6826, 6830, 6833, 6836, 6840, 6843, 6846, 6850, 6853, 6856, 6860, 6863, 6866) THEN
									1
								WHEN operProd.ClaGrupoCosteo IN (9999) THEN
									2
								ELSE
									0
							END
						),
					FechaUltimaMod = GETDATE(),
					ClaUsuarioMod = @pnClaUsuarioMod,
					NombrePcMod = @psNombrePcMod
				FROM #tblOperacionProduccion operProd

			END 



			-- /*******************************************
			-- * Composiciones de MidContinent
			-- *******************************************/
			--IF @pnClaUnidadNegocio IN (8)
			--BEGIN 

			--	INSERT INTO #ComposicionMid 
			--	EXEC CTSSch.CTS_CU999_Pag999_Boton_ConexionRemota_Proc		@psNomSistema	= '@@ConexionRemota_127',	
			--																@pnPROCID		= @@PROCID,
			--																@pnClaUbicacion = @pnClaUbicacion, 
			--																@psSp			= 'MSW_ObtenerComposicionArtsParaCostos_SRV',
			--																@pv1			= @pnClaUbicacion,
			--																@pv2			= @pnClaAnioMes

			--	INSERT INTO #Composicion (ClaAnioMes,ClaUbicacion,ClaArticulo,ClaArticuloMP,PorcComposicion)
			--	SELECT ClaAnioMes,ClaUbicacion,ClaArticulo,ClaArticuloMP,CantComposicion 
			--	FROM #ComposicionMid 

			--	--GOTO Grabar
			--END 




			 /*******************************************
			 * Composiciones de PLO
			 *******************************************/
			IF @pnClaUnidadNegocio NOT IN (1,2)
			BEGIN 
				SET @CmdSql = ''

				SET @CmdSql =   ' SELECT ' + CONVERT(VARCHAR(10), @pnClaAnioMes) 
							  + ' , ClaPlanta, ClaArticulo, ClaArticuloComp, PorcComposicion FROM ' 
							  + CTSSch.CTS_CU999_Pag999_Boton_ConexionRemota_Fn('@@ConexionRemota_18', 0, 'ManRelArticuloComposicionVw')
							  + ' x WHERE x.ClaPlanta =' + STR(@pnClaUbicacion) 
							  + ' AND ClaComposicion=1' 

				INSERT INTO #Composicion 
					(ClaAnioMes,ClaUbicacion,ClaArticulo,ClaArticuloMP,PorcComposicion)
				EXEC CTSSch.CTS_CU999_Pag999_Boton_ConexionRemota_Proc 
					  @psNomSistema = '@@ConexionRemota_18',	@pnClaUbicacion = @pnClaUbicacion, 
					  @psQuery		= @CmdSql,					@pnPROCID		= @@PROCID
	


				/*	$INI_REGLA_VALUACIONDESPERDICIOSYSEGUNDAS
    					Autor		:	arodriguez
    					Fecha		: 	01/February/2017 11:51:54
    					Descripcion	:	Mejora 2608: Valuación del Inventario de Desperdicios y Segundas de Alambres
								El inventario de desperdicios y segundas se valuará de acuerdo al valor del alambrón más usado por cada ubicación. 
								Para esto, los movimientos entrada por reclasificación, entrada por segundas y entrada por recepción de PT se reasignarán 
								en movimientos virtuales de producción para que dichos movimientos adquieran el valor del alambrón más usado 
								de la ubicación y participen en el cálculo del CPM.
    				$FIN_REGLA_VALUACIONDESPERDICIOSYSEGUNDAS
				*/
				INSERT INTO #sumPlo		-- DamarisMR 09Mzo2018
				SELECT x.ClaAnioMes, x.ClaEscenario, x.ClaUbicacion, x.ClaArticulo, SUM(x.Toneladas) as Toneladas
				--INTO #sumPlo			-- DamarisMR 09Mzo2018
				FROM CtsSch.CtsTraPloMov x (NOLOCK) 
					LEFT JOIN CtsSch.CtsTiCatUbicacionVw u ON u.ClaUbicacion = x.ClaUbicacion
					LEFT JOIN CtsSch.CtsArtCatArticuloVw a ON a.ClaArticulo = x.ClaArticulo
					INNER JOIN CtsSch.CtsVtaCatGrupoEstadisticoVw g4 ON a.ClaGpoEstadistico	= g4.ClaGrupoEstadistico	AND g4.NivelActual = 4
				WHERE x.ClaAnioMes=@pnClaAnioMes AND x.ClaEscenario=@pnClaEscenario AND u.ClaUbicacion = @pnClaUbicacion AND x.ClaMovCPM = 3 /*Ent Traspaso*/
					AND u.ClaUnidadNegocio IN (3,5,6)  /*Alambreras e industriales*/
					AND g4.Nivel01= 2/*2-ALAMBRON*/
				GROUP BY x.ClaAnioMes, x.ClaEscenario, x.ClaUbicacion, x.ClaArticulo

				/*******************************************
				Inserto las composiciones para segundas y desperdicios.
				********************************************/
				INSERT INTO #Composicion(ClaAnioMes,		ClaUbicacion,	ClaArticulo,	ClaArticuloMP,	PorcComposicion, EsArticuloSegDesp)
				SELECT DISTINCT 
						plo.ClaAnioMes,	plo.ClaUbicacion, plo.ClaArticulo, y.ClaArticulo AS ClaArticuloMp,	100 AS PorcComposicion, EsArticuloSegDesp
				FROM(	SELECT x.ClaAnioMes, x.ClaEscenario, x.ClaUbicacion, MAX(Toneladas) AS Toneladas
						FROM #sumPlo x
						GROUP BY x.ClaAnioMes, x.ClaEscenario, x.ClaUbicacion ) AS t
				INNER JOIN #sumPlo y ON t.ClaAnioMes = y.ClaAnioMes and t.ClaEscenario= y.ClaEscenario and t.ClaUbicacion= y.ClaUbicacion and t.Toneladas= y.Toneladas
				INNER JOIN CtsSch.CtsTraPloMov plo (NOLOCK) ON t.ClaAnioMes = plo.ClaAnioMes and t.ClaEscenario= plo.ClaEscenario and t.ClaUbicacion= plo.ClaUbicacion AND esArticuloSegDesp=1 AND plo.ClaUbicacion = @pnClaUbicacion
				WHERE NOT EXISTS (	SELECT	1 FROM #Composicion c 
									WHERE	c.ClaAnioMes  = plo.ClaAnioMes	 AND @pnClaEscenario= plo.ClaEscenario AND c.ClaUbicacion= plo.ClaUbicacion AND 
											c.ClaArticulo = plo.ClaUbicacion AND c.ClaArticuloMP= y.ClaArticulo
				)

				/*	$INI_REGLA_NUEVAREGLA
    					Autor		:	arodriguez
    					Fecha		: 	02/February/2017 04:22:03
    					Descripcion	:	Se deben de borrar las composiciones que vienen de los articulos de segundas y desperdicios de manufactura
    				$FIN_REGLA_NUEVAREGLA*/

				DELETE 
				FROM #Composicion
				WHERE EsArticuloSegDesp = 0 
				AND EXISTS (	SELECT 1 FROM #Composicion c2 
								WHERE	#Composicion.claaniomes			= c2.claaniomes		AND #Composicion.ClaUbicacion	= c2.ClaUbicacion	AND
										#Composicion.ClaArticulo		= c2.ClaArticulo	AND	c2.EsArticuloSegDesp = 1
				)

				-- Copiar porcentaje original de composision, solo para tenerlo como respaldo
				UPDATE #Composicion
				SET
					PorcComposicionOrig = PorcComposicion
				WHERE ClaUbicacion = @pnClaUbicacion

				-- DamarisMR 09Mzo2018
				DELETE FROM #sumPlo

				--GOTO Grabar
			END 

			
			-- DamarisMR 09Mzo2018
			UPDATE @tUbicaciones SET Procesada = 1 WHERE ClaUbicacion = @pnClaUbicacion AND Procesada = 0

		END  --While


		--Grabar:


		DELETE c FROM CTSSch.CtsTraComposicion c
		INNER JOIN @tUbicaciones u ON u.ClaUbicacion = c.ClaUbicacion													-- DamarisMR 09Mzo2018
		WHERE ClaAnioMes =  @pnClaAnioMes AND ClaEscenario = @pnClaEscenario --AND ClaUbicacion = @pnClaUbicacion		-- DamarisMR 09Mzo2018
		
		INSERT INTO CTSSch.CtsTraComposicion (
				ClaAnioMes,		ClaEscenario,	 ClaUbicacion,	ClaArticulo,  ClaArticuloMP,  PorcComposicion, PorcComposicionOrig
		)
		SELECT  ClaAnioMes,     @pnClaEscenario,  ClaUbicacion,	ClaArticulo,  ClaArticuloMP,  SUM(PorcComposicion), SUM(PorcComposicionOrig)
		FROM #Composicion
		GROUP BY ClaAnioMes,    ClaUbicacion,	  ClaArticulo,	ClaArticuloMP


		IF OBJECT_ID('tempdb..#Composicion') IS NOT NULL
			DROP TABLE #Composicion

		IF OBJECT_ID('tempdb..#ComposicionAce') IS NOT NULL
			DROP TABLE #ComposicionAce

		IF OBJECT_ID('tempdb..#tblOperacionProduccion') IS NOT NULL
			DROP TABLE #tblOperacionProduccion

		IF OBJECT_ID('tempdb..#ComposicionMid') IS NOT NULL
			DROP TABLE #ComposicionMid

		IF OBJECT_ID('tempdb..#sumPlo') IS NOT NULL
			DROP TABLE #sumPlo
	  
END





GO
